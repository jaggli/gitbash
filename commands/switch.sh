#!/usr/bin/env bash

# Source common utilities
SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_utils.sh
source "$SOURCE_DIR/_utils.sh"

# Print the branch list for fzf: "<label>: <name>\t<type>\t<name>"
# Most recently committed branches first; the current branch (nothing to
# switch to) is the last local one. No subprocess per branch: a repository can
# have thousands of remote branches, and the list is rebuilt after each delete.
_switch_list_branches() {
  local current base="" base_ref merged="" name remote_name local_names remote_names nl=$'\n'
  current=$(gb_current_branch) || current=""
  if base=$(gb_base_branch 2>/dev/null); then
    base_ref=$(gb_base_ref "$base")
    merged=$(git for-each-ref --merged "$base_ref" --format='%(refname:lstrip=2)' refs/heads 2>/dev/null)
  fi
  merged="$nl$merged$nl"

  local_names=$(git for-each-ref --sort=-committerdate --format='%(refname:lstrip=2)' refs/heads)
  while IFS= read -r name; do
    [[ -z "$name" || "$name" == "$current" ]] && continue
    if [[ "$name" != "$base" && "$merged" == *"$nl$name$nl"* ]]; then
      printf 'merged: %s\tlocal\t%s\n' "$name" "$name"
    else
      printf 'local: %s\tlocal\t%s\n' "$name" "$name"
    fi
  done <<< "$local_names"
  [[ -n "$current" ]] && printf 'local: %s\tlocal\t%s\n' "$current" "$current"

  # Remote branches without a local branch of the same name
  local printed_spacer=false
  local_names="$nl$local_names$nl"
  remote_names=$(git for-each-ref --sort=-committerdate --format='%(refname:lstrip=2)' refs/remotes)
  while IFS= read -r name; do
    # Skip symbolic refs like "origin" (origin/HEAD)
    [[ -z "$name" || "$name" != */* || "$name" == */HEAD ]] && continue
    remote_name="${name#*/}"
    [[ "$local_names" == *"$nl$remote_name$nl"* ]] && continue
    if [[ "$printed_spacer" == false ]]; then
      printf '─────────────────────────────\tspacer\t\n'
      printed_spacer=true
    fi
    printf 'remote: %s\tremote\t%s\n' "$name" "$name"
  done <<< "$remote_names"
}

# Fetch one branch from the remote ("<name>" or "<remote>/<name>").
# Returns 1 if it is not a valid branch name or the remote has no such branch.
_switch_fetch_branch() {
  local remote name
  remote=$(gb_remote)
  name="${1#"$remote"/}"
  _gb_valid_branch_name "$name" || return 1
  git fetch --quiet "$remote" "+refs/heads/$name:refs/remotes/$remote/$name" 2>/dev/null
}

# Delete the local branch of a list line (called from fzf via 'switch --delete-branch')
_switch_delete_branch() {
  local line="$1" type name current count
  type=$(printf '%s' "$line" | cut -f2)
  name=$(printf '%s' "$line" | cut -f3)
  current=$(gb_current_branch) || current=""

  _switch_pause() { prompt_read "Press Enter to continue..." _ || true; }

  if [[ "$type" != "local" ]]; then
    echo "Only local branches can be deleted here. Use 'stale' to delete remote branches."
    _switch_pause
    return 0
  fi
  if [[ "$name" == "$current" ]]; then
    print_warning "'$name' is the current branch - switch to another branch first."
    _switch_pause
    return 0
  fi
  if gb_is_protected "$name"; then
    print_warning "'$name' is protected (GITBASH_PROTECTED_BRANCHES)."
    _switch_pause
    return 0
  fi

  gb_confirm --strict "Delete local branch '$name'?" n || return 0
  # LC_ALL=C: the English message is matched below
  local out
  if out=$(LC_ALL=C git branch -d "$name" 2>&1); then
    print_success "Deleted $name"
    return 0
  fi
  # Not about unmerged commits (e.g. checked out in another worktree): forcing won't help
  if [[ "$out" != *"not fully merged"* ]]; then
    print_error "Could not delete '$name':"
    printf '%s\n' "$out" | gb_sanitize | sed 's/^/    /' >&2
    _switch_pause
    return 0
  fi

  local base_ref=HEAD base
  base=$(gb_base_branch 2>/dev/null) && base_ref=$(gb_base_ref "$base")
  count=$(git rev-list --count "refs/heads/$name" --not --remotes "$base_ref" 2>/dev/null || echo "?")
  print_warning "'$name' has $count commit(s) that are not merged or pushed:"
  git log --oneline -n 10 "refs/heads/$name" --not --remotes 2>/dev/null | gb_sanitize | sed 's/^/    /'
  if gb_confirm --strict "Force-delete '$name' and lose these commits?" n; then
    if git branch -D "$name" >/dev/null 2>&1; then
      print_success "Force-deleted $name"
    else
      print_error "Failed to delete $name"
      _switch_pause
    fi
  fi
}

# Select and switch to a branch using fzf
switch() {
  # Internal entry points used by fzf bindings
  case "${1:-}" in
    --list-branches)
      _switch_list_branches
      return 0
      ;;
    --delete-branch)
      _switch_delete_branch "${2:-}"
      return 0
      ;;
    -v|--version)
      echo "gitbash ${FUNCNAME[0]} v$VERSION"
      return 0
      ;;
    -h|--help)
      gb_help << 'EOF'
Usage: switch [FILTER...]
       switch -

Select a git branch using fzf and switch to it.

Arguments:
  FILTER...     Optional search words to pre-fill fzf (joined with spaces).
                Switches directly on an exact branch name, or if exactly
                one branch name contains them. If no known branch matches,
                or FILTER is a name with a '/' that is not known locally,
                the branch is looked up on the remote first.
  -             Switch back to the previous branch (like 'git switch -')

Options:
  -h, --help    Show this help message

Behavior:
  - Lists local branches ("merged:" = fully merged into the base branch)
    and remote branches that have no local branch yet, each with the most
    recently committed first
  - For remote branches, creates a local tracking branch
  - After switching, offers to fast-forward if the branch is behind its upstream

Keys:
  Enter    Switch to the selected branch
  Del      Delete the selected local branch (asks first, default: no;
           unmerged commits are shown and need a second confirmation)
  Esc      Exit

Examples:
  $ switch
  $ switch captcha
  $ switch LOVE-123
  $ switch -

Requirements:
  - Must be in a git repository
  - fzf must be installed

EOF
      return 0
      ;;
  esac

  # Back to the previous branch
  if [[ $# -eq 1 && "$1" == "-" ]]; then
    require_git_repo || return 1
    if ! git switch -; then
      print_error "Could not switch to the previous branch."
      return 1
    fi
    print_success "Switched to branch: $(gb_current_branch)"
    gb_offer_fast_forward
    return
  fi

  # Branch names never start with '-': anything like that is a mistyped option
  local arg
  for arg in "$@"; do
    case "$arg" in
      -h|--help) switch --help; return 0 ;;
      -*) print_error "Unknown option: $arg"; echo "Usage: switch [FILTER...]" >&2; return 1 ;;
    esac
  done

  require_git_repo || return 1
  require_fzf || return 1

  local current_branch filter="$*"
  current_branch=$(gb_current_branch) || current_branch="(detached HEAD)"

  local branch_list
  branch_list=$(_switch_list_branches)
  if [[ -z "$branch_list" ]]; then
    echo "No branches found in this repository."
    return 0
  fi

  # -----------------------------
  # Exact or single match: switch directly
  # -----------------------------
  local selected="" query="$filter"
  if [[ -n "$filter" ]]; then
    # An exact branch name wins even if other branches contain it too
    # (local first, then a remote branch like "origin/<filter>")
    selected=$(printf '%s\n' "$branch_list" | awk -F'\t' -v f="$filter" '$2 == "local" && $3 == f { print; exit }')
    if [[ -z "$selected" ]]; then
      selected=$(printf '%s\n' "$branch_list" | awk -F'\t' -v f="$filter" '$2 == "remote" && ($3 == f || substr($3, index($3, "/") + 1) == f) { print; exit }')
    fi
    [[ -n "$selected" ]] && print_info "Exact match found, switching directly..."
  fi
  # Branches whose name contains the filter
  local matches="" match_count=0
  if [[ -n "$filter" && -z "$selected" ]]; then
    matches=$(printf '%s\n' "$branch_list" |
      awk -F'\t' -v f="$filter" 'BEGIN { f = tolower(f) } $2 != "spacer" && index(tolower($3), f)')
    [[ -n "$matches" ]] && match_count=$(printf '%s\n' "$matches" | wc -l | tr -d ' ')
  fi
  # It may be a branch that was pushed since the last fetch. Asking the remote
  # takes a moment, so only when nothing known matches, or the filter looks
  # like a whole branch name ("feature/x") rather than a search word.
  if [[ -n "$filter" && -z "$selected" ]] && [[ "$match_count" == "0" || "$filter" == */* ]] &&
     _switch_fetch_branch "$filter"; then
    local remote name
    remote=$(gb_remote)
    name="${filter#"$remote"/}"
    branch_list=$(_switch_list_branches)
    # (the list shows the local branch instead, if "<remote>/<name>" has one)
    selected=$(printf '%s\n' "$branch_list" | awk -F'\t' -v r="$remote/$name" -v n="$name" \
      '($2 == "remote" && $3 == r) || ($2 == "local" && $3 == n) { print; exit }')
    [[ -n "$selected" ]] && print_info "Found on $remote, switching directly..."
  fi
  if [[ -n "$filter" && -z "$selected" ]]; then
    if [[ "$match_count" == "1" ]]; then
      selected="$matches"
      print_info "Single match found, switching directly..."
    elif [[ "$match_count" == "0" ]]; then
      query=""
    fi
  fi

  # -----------------------------
  # fzf picker
  # -----------------------------
  if [[ -z "$selected" ]]; then
    local bin_q
    printf -v bin_q '%q' "${GITBASH_BIN:-gitbash}"
    selected=$(run_fzf \
        --height=40% \
        --reverse \
        --border \
        -i \
        --query="$query" \
        --delimiter=$'\t' \
        --with-nth=1 \
        --bind="del:execute($bin_q switch --delete-branch {} < /dev/tty > /dev/tty 2>&1)+reload($bin_q switch --list-branches)" \
        --preview="
          type=\$(printf '%s' {} | cut -f2); name=\$(printf '%s' {} | cut -f3)
          case \"\$type\" in
            local) ref=\"refs/heads/\$name\" ;;
            remote) ref=\"refs/remotes/\$name\" ;;
            *) echo 'Spacer - not selectable'; exit 0 ;;
          esac
          git log --color=\$GB_COLOR -n 1 --format='%C(bold cyan)Author:%C(reset) %an%n%C(bold cyan)Date:%C(reset) %ar (%ad)%n%C(bold cyan)Message:%C(reset) %s%n' --date=format:'%Y-%m-%d %H:%M' \"\$ref\" 2>/dev/null
          echo
          git log --oneline --color=\$GB_COLOR -n 10 \"\$ref\" 2>/dev/null
        " \
        --preview-window=right:50% \
        --header="[Enter] switch | [Del] delete local branch | [Esc] exit | Current: $current_branch" \
        <<< "$branch_list"
    ) || true
  fi

  if [[ -z "$selected" ]]; then
    echo "No branch selected."
    return 0
  fi

  local branch_type branch_name
  branch_type=$(printf '%s' "$selected" | cut -f2)
  branch_name=$(printf '%s' "$selected" | cut -f3)
  # Only accept well-formed list lines ("<label>\t<type>\t<name>")
  if [[ ( "$branch_type" != "local" && "$branch_type" != "remote" ) || -z "$branch_name" ]]; then
    echo "No branch selected."
    return 0
  fi

  # -----------------------------
  # Switch
  # -----------------------------
  if [[ "$branch_type" == "local" ]]; then
    git switch "$branch_name" || { print_error "Failed to switch branch."; return 1; }
  else
    local local_branch="${branch_name#*/}"
    if git show-ref --verify --quiet "refs/heads/$local_branch"; then
      git switch "$local_branch" || { print_error "Failed to switch branch."; return 1; }
    else
      echo "Creating local branch '$local_branch' tracking '$branch_name'"
      git switch -c "$local_branch" --track "refs/remotes/$branch_name" || { print_error "Failed to switch branch."; return 1; }
    fi
  fi
  print_success "Switched to branch: $(gb_current_branch)"

  # Offer to fast-forward if behind the upstream
  gb_offer_fast_forward
}
