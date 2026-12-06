#!/usr/bin/env bash

# Source common utilities
SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_utils.sh
source "$SOURCE_DIR/_utils.sh"

# Returns 0 if the branch was squash-merged: a commit with its combined changes
# already exists in the base. (Branches merged with their history are found
# with one 'git for-each-ref --merged' for all of them.)
_cleanup_is_squash_merged() {
  local branch="$1" base_ref="$2" merge_base squashed
  merge_base=$(git merge-base "$base_ref" "$branch" 2>/dev/null) || return 1
  squashed=$(git commit-tree "$branch^{tree}" -p "$merge_base" -m "gitbash squash check" 2>/dev/null) || return 1
  [[ "$(git cherry "$base_ref" "$squashed" 2>/dev/null)" == "-"* ]]
}

# Branches that are checked out in a worktree, one "<branch>\t<path>" per line.
# git refuses to delete them.
_cleanup_worktree_branches() {
  local line path=""
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) path="${line#worktree }" ;;
      "branch refs/heads/"*) printf '%s\t%s\n' "${line#branch refs/heads/}" "$path" ;;
    esac
  done < <(git worktree list --porcelain 2>/dev/null)
}

# Unix timestamp of N days ago
_cleanup_days_ago() {
  local days="$1" ts
  ts=$(date -v-"${days}d" +%s 2>/dev/null) ||
    ts=$(date -d "${days} days ago" +%s 2>/dev/null) ||
    ts=$(( $(date +%s) - days * 86400 ))
  echo "$ts"
}

# Cleanup local branches that are no longer needed
cleanup() {
  local json_mode=false
  local dry_run=false
  local days_threshold="${GITBASH_CLEANUP_DAYS:-7}"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -v|--version)
        echo "gitbash ${FUNCNAME[0]} v$VERSION"
        return 0
        ;;
      -h|--help)
        gb_help << 'EOF'
Usage: cleanup [OPTIONS]

Find and delete local branches that are no longer needed.

Options:
  -h, --help       Show this help message
  --json           Output branch data as JSON (non-interactive)
  -n, --dry-run    List the branches that would be pre-selected, without deleting
  --days=N         Override stale threshold (default: 7 days, configurable via GITBASH_CLEANUP_DAYS)
  -y, --yes        Delete the pre-selected branches without the picker (safe delete only)

Labels:
  [MERGED]  All changes are in the base branch (merged, fast-forwarded or squash-merged).
            Pre-selected when the remote branch is gone or it is older than N days.
  [STALE]   No commits in N+ days. Pre-selected only if everything is pushed.
  [GONE]    Remote branch was deleted, but the changes are NOT in the base branch.
  [RECENT]  Commits in the last N days.
  "N unpushed" means N commits exist only on your machine.
  "in worktree" means the branch is checked out in another worktree: it is
  never pre-selected and cannot be deleted from here.

Protected branches (base branch and GITBASH_PROTECTED_BRANCHES) are never listed.

Navigation:
  ↑/↓           Navigate through branches
  TAB           Select/deselect branch
  Enter         Delete selected branch(es)
  ESC/Ctrl-C    Exit without action

Deleting:
  - Only deletes LOCAL branches (never touches the remote)
  - If the current branch is selected, switches to the base branch first
  - Uses 'git branch -d'. Branches with unmerged commits are listed and only
    force-deleted after a separate confirmation (default: no).

Examples:
  $ cleanup
  $ cleanup --dry-run
  $ cleanup --days=14
  $ cleanup --json

Requirements:
  - Must be in a git repository
  - fzf (not required for --json, --dry-run or --yes)

EOF
        return 0
        ;;
      --json)
        json_mode=true
        shift
        ;;
      -n|--dry-run)
        dry_run=true
        shift
        ;;
      --days=*|--days)
        if [[ "$1" == --days ]]; then
          days_threshold="${2:-}"
          shift
        else
          days_threshold="${1#--days=}"
        fi
        if ! [[ "$days_threshold" =~ ^[1-9][0-9]*$ ]]; then
          print_error "Invalid days value: $days_threshold"
          return 1
        fi
        shift
        ;;
      -y|--yes)
        GITBASH_ASSUME_YES=1
        shift
        ;;
      *)
        print_error "Unknown option: $1"
        return 1
        ;;
    esac
  done

  local interactive=true
  if [[ "$json_mode" == true || "$dry_run" == true || "${GITBASH_ASSUME_YES:-}" == "1" ]]; then
    interactive=false
  fi

  # -----------------------------
  # 1. Prerequisites
  # -----------------------------
  if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if [[ "$json_mode" == true ]]; then echo "[]"; else print_error "Not inside a git repository."; fi
    return 1
  fi
  if [[ "$interactive" == true ]]; then
    require_fzf || return 1
  fi

  local remote
  remote=$(gb_remote)
  if [[ "$json_mode" == true ]]; then
    gb_fetch_prune "$remote" --silent
  else
    gb_fetch_prune "$remote"
  fi

  local base_branch base_ref
  if ! base_branch=$(gb_base_branch); then
    if [[ "$json_mode" == true ]]; then echo "[]"; else print_error "Could not detect the base branch. Set GITBASH_BASE_BRANCH."; fi
    return 1
  fi
  GB_BASE="$base_branch"
  base_ref=$(gb_base_ref "$base_branch")

  local current_branch
  current_branch=$(gb_current_branch) || current_branch=""

  # -----------------------------
  # 2. Classify local branches
  # -----------------------------
  local threshold_ago
  threshold_ago=$(_cleanup_days_ago "$days_threshold")

  # Branches whose history is in the base, and branches checked out in another
  # worktree: one git call each, instead of one per branch
  local nl=$'\n' tab=$'\t' ancestors worktrees
  ancestors="$nl$(git for-each-ref --merged "$base_ref" --format='%(refname:lstrip=2)' refs/heads 2>/dev/null)$nl"
  worktrees="$nl$(_cleanup_worktree_branches)$nl"

  # Entry: preselect, label, timestamp, branch, relative date, email, unpushed,
  # in another worktree (0/1), author name. Separated by \x1f, which can't be
  # in a branch name ("|" can).
  local entries=()
  local sep=$'\x1f'
  local branch ts rel email name upstream track unpushed merged label preselect in_worktree
  while IFS="$sep" read -r branch ts rel email upstream track name; do
    [[ -z "$branch" ]] && continue
    gb_is_protected "$branch" && continue

    merged=false
    if [[ "$ancestors" == *"$nl$branch$nl"* ]]; then
      merged=true
    elif _cleanup_is_squash_merged "refs/heads/$branch" "$base_ref"; then
      merged=true
    fi

    # Nothing is unpushed when the tip is in its remote branch or in the remote
    # base branch: no need to ask git
    if [[ "$upstream" == refs/remotes/* && ( -z "$track" || "$track" == "[behind "* ) ]] ||
       [[ "$base_ref" == refs/remotes/* && "$ancestors" == *"$nl$branch$nl"* ]]; then
      unpushed=0
    else
      unpushed=$(git rev-list --count "refs/heads/$branch" --not --remotes 2>/dev/null || echo 0)
    fi

    in_worktree=0
    [[ "$branch" != "$current_branch" && "$worktrees" == *"$nl$branch$tab"* ]] && in_worktree=1

    preselect=0
    if [[ "$merged" == true ]]; then
      label="MERGED"
      if [[ "$track" == "[gone]" || "$ts" -lt "$threshold_ago" ]]; then
        preselect=1
      fi
    elif [[ "$track" == "[gone]" ]]; then
      label="GONE"
    elif [[ "$ts" -lt "$threshold_ago" ]]; then
      label="STALE"
      [[ "$unpushed" == "0" ]] && preselect=1
    else
      label="RECENT"
    fi
    [[ "$in_worktree" == 1 ]] && preselect=0
    entries+=("$preselect$sep$label$sep$ts$sep$branch$sep$rel$sep$email$sep$unpushed$sep$in_worktree$sep$name")
  done < <(git for-each-ref \
      --format="%(refname:lstrip=2)%1f%(committerdate:unix)%1f%(committerdate:relative)%1f%(authoremail)%1f%(upstream)%1f%(upstream:track)%1f%(authorname)" \
      refs/heads 2>/dev/null)

  # Pre-selected first, then newest first
  local sorted=()
  if [[ ${#entries[@]} -gt 0 ]]; then
    while IFS= read -r line; do
      sorted+=("$line")
    done < <(printf '%s\n' "${entries[@]}" | sort -t"$sep" -k1,1rn -k3,3rn)
  fi

  # -----------------------------
  # 3. JSON output
  # -----------------------------
  if [[ "$json_mode" == true ]]; then
    local json="[" first=true entry category selected_json
    for entry in ${sorted[@]+"${sorted[@]}"}; do
      IFS="$sep" read -r preselect label ts branch rel email unpushed in_worktree name <<< "$entry"
      email="${email#<}"
      email="${email%>}"
      case "$label" in
        MERGED) category="merged" ;;
        GONE) category="gone" ;;
        STALE) category="stale" ;;
        *) category="recent" ;;
      esac
      selected_json=false
      [[ "$preselect" == 1 ]] && selected_json=true
      gb_json_escape_to email "$email"
      gb_json_escape_to name "$name"
      gb_json_escape_to branch "$branch"
      gb_json_escape_to rel "$rel"
      [[ "$first" == true ]] && first=false || json+=","
      json+="{\"last_change_timestamp\":$ts,\"author_email\":\"$email\",\"author_name\":\"$name\",\"name\":\"$branch\",\"last_change_relative\":\"$rel\",\"category\":\"$category\",\"preselected\":$selected_json,\"unpushed_commits\":$unpushed}"
    done
    echo "$json]"
    return 0
  fi

  if [[ ${#sorted[@]} -eq 0 ]]; then
    echo "No local branches to clean up."
    return 0
  fi

  # -----------------------------
  # 4. Select branches
  # -----------------------------
  local selected=()
  local preselect_count=0 entry
  for entry in "${sorted[@]}"; do
    [[ "${entry%%"$sep"*}" == "1" ]] && preselect_count=$((preselect_count + 1))
  done

  if [[ "$interactive" == false ]]; then
    for entry in "${sorted[@]}"; do
      IFS="$sep" read -r preselect label ts branch rel email unpushed in_worktree name <<< "$entry"
      [[ "$preselect" == "1" ]] && selected+=("$branch")
    done
    if [[ ${#selected[@]} -eq 0 ]]; then
      echo "No branches to clean up (none pre-selected)."
      return 0
    fi
    if [[ "$dry_run" == true ]]; then
      echo "Would delete ${#selected[@]} branch(es):"
      printf '  - %s\n' "${selected[@]}" | gb_sanitize
      return 0
    fi
  else
    local abort_label="✖ Abort" list="" display note row
    local max_len=60
    for entry in "${sorted[@]}"; do
      IFS="$sep" read -r preselect label ts branch rel email unpushed in_worktree name <<< "$entry"
      display="$branch"
      if [[ ${#display} -gt $max_len ]]; then
        display="${display:0:$((max_len - 3))}..."
      fi
      note=""
      [[ "$unpushed" != "0" ]] && note="  ($unpushed unpushed)"
      [[ "$branch" == "$current_branch" ]] && note+="  (current)"
      [[ "$in_worktree" == 1 ]] && note+="  (in worktree)"
      printf -v row "%-9s %-${max_len}s  %s%s" "[$label]" "$display" "$rel" "$note"
      list+="$row$tab$branch$nl"
    done
    list+="$abort_label$tab"

    # Toggle the first N (pre-selected) items once the list is loaded
    local toggle_sequence="first" i
    for ((i = 0; i < preselect_count; i++)); do
      toggle_sequence+="+toggle+down"
    done
    toggle_sequence+="+first"

    local selection
    selection=$(run_fzf \
        --prompt="Local branches to clean up > " \
        -i \
        --reverse \
        --border \
        --header="[TAB] toggle | [Enter] delete selected | [ESC] exit
${#sorted[@]} branches, $preselect_count pre-selected" \
        --multi \
        --delimiter=$'\t' \
        --with-nth=1 \
        --preview='
            branch=$(printf "%s" {} | cut -f2)
            if [[ -z "$branch" ]]; then echo "Exit without action"; exit 0; fi
            echo "Branch: $branch"
            echo
            unpushed=$(git log --oneline --color=$GB_COLOR "refs/heads/$branch" --not --remotes 2>/dev/null)
            if [[ -n "$unpushed" ]]; then
                echo "Unpushed commits (only on this machine):"
                echo "$unpushed"
                echo
            fi
            echo "Recent commits:"
            git log --oneline --color=$GB_COLOR -n 15 "refs/heads/$branch" 2>/dev/null
        ' \
        --preview-window=right:40% \
        --bind "load:$toggle_sequence" \
        <<< "$list"
    ) || true

    if [[ -z "$selection" ]]; then
      echo "Exited."
      return 0
    fi

    local line
    while IFS= read -r line; do
      branch=$(printf '%s' "$line" | cut -f2)
      [[ -n "$branch" ]] && selected+=("$branch")
    done <<< "$selection"

    if [[ ${#selected[@]} -eq 0 ]]; then
      echo "Aborted."
      return 0
    fi
  fi

  # -----------------------------
  # 5. Confirm and delete
  # -----------------------------
  local need_switch=false only_merged=true merged_list=" " label_of
  for entry in "${sorted[@]}"; do
    IFS="$sep" read -r preselect label ts branch rel email unpushed in_worktree name <<< "$entry"
    [[ "$label" == "MERGED" ]] && merged_list+="$branch "
  done
  echo "Selected local branches to delete:"
  for branch in "${selected[@]}"; do
    label_of=""
    [[ "$branch" == "$current_branch" ]] && { need_switch=true; label_of=" (current branch)"; }
    [[ "$merged_list" == *" $branch "* ]] || only_merged=false
    echo "  - $branch$label_of" | gb_sanitize
  done
  if [[ "$need_switch" == true ]]; then
    echo "Will switch to '$base_branch' first."
  fi

  local default="n"
  [[ "$only_merged" == true ]] && default="y"
  if ! gb_confirm "Delete these ${#selected[@]} local branch(es)?" "$default"; then
    echo "Deletion cancelled."
    return 0
  fi

  if [[ "$need_switch" == true ]]; then
    print_info "Switching to '$base_branch'..."
    if ! git switch --quiet "$base_branch"; then
      print_error "Failed to switch to '$base_branch'. Nothing was deleted."
      return 1
    fi
  fi

  # git's reason for a failed delete, indented
  _cleanup_report_failure() {
    print_error "Failed to delete $1:"
    printf '%s\n' "$2" | gb_sanitize | sed 's/^/    /' >&2
  }

  local refused=() out wt_path
  for branch in "${selected[@]}"; do
    if [[ "$branch" != "$current_branch" && "$worktrees" == *"$nl$branch$tab"* ]]; then
      wt_path="${worktrees#*"$nl$branch$tab"}"
      print_warning "Skipped $branch: it is checked out in the worktree ${wt_path%%"$nl"*}"
      continue
    fi
    if [[ "$merged_list" == *" $branch "* ]]; then
      # Verified merged (including squash merges): git's own check may not see it
      if out=$(git branch -D --quiet "$branch" 2>&1); then
        print_success "Deleted $branch"
      else
        _cleanup_report_failure "$branch" "$out"
      fi
    # LC_ALL=C: the English message is matched below
    elif out=$(LC_ALL=C git branch -d "$branch" 2>&1); then
      print_success "Deleted $branch"
    elif [[ "$out" == *"not fully merged"* ]]; then
      refused+=("$branch")
    else
      _cleanup_report_failure "$branch" "$out"
    fi
  done

  if [[ ${#refused[@]} -gt 0 ]]; then
    echo
    print_warning "These branches have commits that are not merged. Deleting them loses those commits:"
    for branch in "${refused[@]}"; do
      echo "  $branch:" | gb_sanitize
      git log --oneline -n 5 "refs/heads/$branch" --not "$base_ref" --remotes 2>/dev/null | gb_sanitize | sed 's/^/      /'
    done
    if gb_confirm --strict "Force-delete these ${#refused[@]} branch(es)?" n; then
      for branch in "${refused[@]}"; do
        if out=$(git branch -D --quiet "$branch" 2>&1); then
          print_success "Force-deleted $branch"
        else
          _cleanup_report_failure "$branch" "$out"
        fi
      done
    else
      echo "Kept: ${refused[*]}"
    fi
  fi
  return 0
}
