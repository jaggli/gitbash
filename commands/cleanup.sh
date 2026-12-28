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

# Worktrees, one "<path>\x1f<HEAD commit>\x1f<branch or empty>" per line.
# The first one is the main worktree, which git can't remove.
_cleanup_worktrees() {
  local line path="" head="" branch=""
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) path="${line#worktree }"; head=""; branch="" ;;
      "HEAD "*) head="${line#HEAD }" ;;
      "branch refs/heads/"*) branch="${line#branch refs/heads/}" ;;
      "") printf '%s\x1f%s\x1f%s\n' "$path" "$head" "$branch" ;;
    esac
  done < <(git worktree list --porcelain 2>/dev/null)
}

# Of the given worktrees, print those without changes or untracked files.
# In parallel: 'git status' takes a second in a large worktree.
_cleanup_clean_worktrees() {
  [[ $# -gt 0 ]] || return 0
  # shellcheck disable=SC2016 # expanded by the inner bash
  printf '%s\0' "$@" | xargs -0 -P 4 -n 1 bash -c '
    [[ -e "$1/.git" ]] && out=$(git -C "$1" status --porcelain --untracked-files=normal 2>/dev/null) &&
      [[ -z "$out" ]] && printf "%s\n" "$1"
    exit 0' _
}

# Of the given commits, print those that are part of a pull request merged into
# the base branch. Finds what git can't: squash merges of a branch that got more
# commits on GitHub ("Update branch"). Prints nothing without gh or on errors.
# Usage: _cleanup_pr_merged <remote> <base branch> <commit>...
_cleanup_pr_merged() {
  local remote="$1" base="$2" url host path query oid i
  shift 2
  [[ $# -gt 0 ]] && command -v gh >/dev/null 2>&1 || return 0
  url=$(gb_web_url "$(git config "remote.$remote.url" 2>/dev/null)") || return 0
  [[ "$(gb_hosting "$url")" == "github" ]] || return 0
  host="${url#*://}"
  path="${host#*/}"
  host="${host%%/*}"
  [[ "$path" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || return 0
  while [[ $# -gt 0 ]]; do
    query="{repository(owner:\"${path%%/*}\",name:\"${path#*/}\"){id "
    i=0
    for oid in "${@:1:100}"; do
      query+="c$i:object(oid:\"$oid\"){...on Commit{oid associatedPullRequests(first:20){nodes{state baseRefName baseRepository{id}}}}} "
      i=$((i + 1))
    done
    shift "$i"
    # shellcheck disable=SC2016 # $repo is a jq variable
    GH_PROMPT_DISABLED=1 gh api graphql --hostname "$host" -f query="$query}}" --jq '
      .data.repository | .id as $repo | .[] | objects | .oid as $oid |
      .associatedPullRequests.nodes[] |
      select(.state == "MERGED" and .baseRepository.id == $repo) | "\($oid) \(.baseRefName)"' 2>/dev/null |
      while IFS= read -r oid; do
        [[ "${oid#* }" == "$base" ]] && printf '%s\n' "${oid%% *}"
      done
  done
  return 0
}

# Unix timestamp of N days ago
_cleanup_days_ago() {
  local days="$1" ts
  ts=$(date -v-"${days}d" +%s 2>/dev/null) ||
    ts=$(date -d "${days} days ago" +%s 2>/dev/null) ||
    ts=$(( $(date +%s) - days * 86400 ))
  echo "$ts"
}

# Cleanup local branches and worktrees that are no longer needed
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

Find and delete local branches and worktrees that are no longer needed.

Options:
  -h, --help       Show this help message
  --json           Output branch data as JSON (non-interactive)
  -n, --dry-run    List what would be pre-selected, without deleting
  --days=N         Override stale threshold (default: 7 days, configurable via GITBASH_CLEANUP_DAYS)
  -y, --yes        Delete what is pre-selected without the picker (safe delete only)

Labels:
  [MERGED]  All changes are in the base branch (merged, fast-forwarded or squash-merged),
            or GitHub shows a merged pull request with them (needs gh).
            Pre-selected when the remote branch is gone or it is older than N days.
  [STALE]   No commits in N+ days. Pre-selected only if everything is pushed.
  [GONE]    Remote branch was deleted, but the changes are NOT in the base branch.
  [RECENT]  Commits in the last N days.
  "N unpushed" means N commits exist only on your machine.

Worktrees:
  "worktree" means the branch is checked out in another worktree, which is
  removed together with the branch. Worktrees without a branch are listed too.
  Pre-selected when merged, without changes or untracked files, and the remote
  branch is gone or the worktree wasn't used for N days; also when its folder is
  missing. Worktrees with changes are only removed after a separate confirmation
  (default: no), locked ones and ones that contain another one never. Ignored files (node_modules, .env) are deleted
  with the worktree.

Protected branches (base branch and GITBASH_PROTECTED_BRANCHES) are never listed.

Navigation:
  ↑/↓           Navigate through the list
  TAB           Select/deselect
  Enter         Delete what is selected
  ESC/Ctrl-C    Exit without action

Deleting:
  - Only deletes LOCAL branches and worktrees (never touches the remote)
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
  - gh (optional, to find branches merged through a pull request)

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

  # Check the worktrees for changes (read from fd 9) while fetching
  local wt_paths=() wt_heads=() wt_branches=() path head branch_name i
  while IFS=$'\x1f' read -r path head branch_name; do
    wt_paths+=("$path")
    wt_heads+=("$head")
    wt_branches+=("$branch_name")
  done < <(_cleanup_worktrees)
  exec 9< <(_cleanup_clean_worktrees ${wt_paths[@]+"${wt_paths[@]:1}"})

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
  # 2. Classify local branches and worktrees
  # -----------------------------
  local threshold_ago
  threshold_ago=$(_cleanup_days_ago "$days_threshold")

  local nl=$'\n' tab=$'\t' sep=$'\x1f' ancestors clean_worktrees
  # Branches whose history is in the base: one git call instead of one per branch
  ancestors="$nl$(git for-each-ref --merged "$base_ref" --format='%(refname:lstrip=2)' refs/heads 2>/dev/null)$nl"
  clean_worktrees="$nl$(cat <&9)$nl"
  exec 9<&-

  local branch oid pr_merged candidates=()
  while IFS="$sep" read -r oid branch; do
    [[ -z "$branch" || "$ancestors" == *"$nl$branch$nl"* ]] && continue
    gb_is_protected "$branch" || candidates+=("$oid")
  done < <(git for-each-ref --format='%(objectname)%1f%(refname:lstrip=2)' refs/heads 2>/dev/null)
  for ((i = 1; i < ${#wt_paths[@]}; i++)); do
    [[ -z "${wt_branches[i]}" && -n "${wt_heads[i]}" ]] && candidates+=("${wt_heads[i]}")
  done
  pr_merged="$nl$(_cleanup_pr_merged "$remote" "$base_branch" ${candidates[@]+"${candidates[@]}"})$nl"

  # State of worktree $1 (an index), in wt_note: empty when it can be removed
  _cleanup_worktree_note() {
    local path="${wt_paths[$1]}" other
    wt_note=""
    if [[ "$1" == 0 ]]; then wt_note="main worktree"; return; fi
    # git would delete a worktree inside this one with everything in it
    for other in "${wt_paths[@]}"; do
      if [[ "$other" == "$path/"* ]]; then wt_note="contains another worktree"; return; fi
    done
    if [[ ! -e "$path" ]]; then
      wt_note="missing"
    elif [[ "$clean_worktrees" != *"$nl$path$nl"* ]]; then
      wt_note="has changes"
    fi
  }

  # Returns 0 if worktree $1 (an index) had no checkout or commit for N days.
  # (A new worktree is on an old commit, so the commit date doesn't tell.)
  _cleanup_worktree_unused() {
    local used
    used=$(git -C "${wt_paths[$1]}" log -g -1 --date=unix --format=%gd HEAD 2>/dev/null)
    used="${used##*@\{}"
    used="${used%\}}"
    [[ "${used:-0}" -lt "$threshold_ago" ]]
  }

  # Entry: preselect, label, timestamp, branch (empty: worktree without one),
  # relative date, email, unpushed, worktree path (empty: none), worktree note,
  # HEAD commit, author name. Separated by \x1f, which can't be in a branch name
  # ("|" can).
  local entries=()
  local ts rel email name upstream track unpushed merged label preselect wt wt_path wt_note
  while IFS="$sep" read -r branch ts rel email upstream track oid name; do
    [[ -z "$branch" ]] && continue
    gb_is_protected "$branch" && continue

    merged=false
    if [[ "$ancestors" == *"$nl$branch$nl"* || "$pr_merged" == *"$nl$oid$nl"* ]]; then
      merged=true
    elif _cleanup_is_squash_merged "refs/heads/$branch" "$base_ref"; then
      merged=true
    fi

    # Nothing is unpushed when the tip is in its remote branch, in the remote
    # base branch or in a pull request: no need to ask git
    if [[ "$upstream" == refs/remotes/* && ( -z "$track" || "$track" == "[behind "* ) ]] ||
       [[ "$base_ref" == refs/remotes/* && "$ancestors" == *"$nl$branch$nl"* ]] ||
       [[ "$pr_merged" == *"$nl$oid$nl"* ]]; then
      unpushed=0
    else
      unpushed=$(git rev-list --count "refs/heads/$branch" --not --remotes 2>/dev/null || echo 0)
    fi

    # Checked out in another worktree?
    wt="" wt_path="" wt_note=""
    if [[ "$branch" != "$current_branch" ]]; then
      for ((i = 0; i < ${#wt_paths[@]}; i++)); do
        if [[ "${wt_branches[i]}" == "$branch" ]]; then
          wt="$i" wt_path="${wt_paths[i]}"
          _cleanup_worktree_note "$i"
          break
        fi
      done
    fi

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
    # An existing worktree: only if it is clean, and the work in it is done
    if [[ "$preselect" == 1 && -n "$wt" && "$wt_note" != "missing" ]]; then
      if [[ -n "$wt_note" || "$merged" == false ]]; then
        preselect=0
      elif [[ "$track" != "[gone]" ]] && ! _cleanup_worktree_unused "$wt"; then
        preselect=0
      fi
    fi
    entries+=("$preselect$sep$label$sep$ts$sep$branch$sep$rel$sep$email$sep$unpushed$sep$wt_path$sep$wt_note$sep$oid$sep$name")
  done < <(git for-each-ref \
      --format="%(refname:lstrip=2)%1f%(committerdate:unix)%1f%(committerdate:relative)%1f%(authoremail)%1f%(upstream)%1f%(upstream:track)%1f%(objectname)%1f%(authorname)" \
      refs/heads 2>/dev/null)

  # Worktrees without a branch (detached HEAD)
  local current_worktree
  current_worktree=$(git rev-parse --show-toplevel 2>/dev/null)
  for ((i = 1; i < ${#wt_paths[@]}; i++)); do
    wt_path="${wt_paths[i]}" oid="${wt_heads[i]}"
    [[ -n "${wt_branches[i]}" || "$wt_path" == "$current_worktree" ]] && continue
    IFS="$sep" read -r ts rel email name < <(git log -1 --format='%ct%x1f%cr%x1f<%ae>%x1f%an' "$oid" -- 2>/dev/null)
    [[ -n "$ts" ]] || continue
    _cleanup_worktree_note "$i"

    merged=false
    if [[ "$pr_merged" == *"$nl$oid$nl"* ]]; then
      merged=true
      unpushed=0
    else
      git merge-base --is-ancestor "$oid" "$base_ref" 2>/dev/null && merged=true
      # Commits that only this worktree keeps: not on the remote or on a branch
      unpushed=$(git rev-list --count "$oid" --not --remotes 2>/dev/null || echo 0)
    fi

    preselect=0
    if [[ "$merged" == true ]]; then
      label="MERGED"
      [[ -z "$wt_note" ]] && _cleanup_worktree_unused "$i" && preselect=1
    elif [[ "$ts" -lt "$threshold_ago" ]]; then
      label="STALE"
    else
      label="RECENT"
    fi
    [[ "$wt_note" == "missing" && "$unpushed" == "0" ]] && preselect=1
    entries+=("$preselect$sep$label$sep$ts$sep$sep$rel$sep$email$sep$unpushed$sep$wt_path$sep$wt_note$sep$oid$sep$name")
  done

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
      IFS="$sep" read -r preselect label ts branch rel email unpushed wt_path wt_note oid name <<< "$entry"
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
      gb_json_escape_to wt_path "$wt_path"
      if [[ -n "$branch" ]]; then branch="\"$branch\""; else branch=null; fi
      if [[ -n "$wt_path" ]]; then wt_path="\"$wt_path\""; else wt_path=null; fi
      [[ "$first" == true ]] && first=false || json+=","
      json+="{\"last_change_timestamp\":$ts,\"author_email\":\"$email\",\"author_name\":\"$name\",\"name\":$branch,\"last_change_relative\":\"$rel\",\"category\":\"$category\",\"preselected\":$selected_json,\"unpushed_commits\":$unpushed,\"worktree\":$wt_path}"
    done
    echo "$json]"
    return 0
  fi

  if [[ ${#sorted[@]} -eq 0 ]]; then
    echo "No local branches or worktrees to clean up."
    return 0
  fi

  # -----------------------------
  # 4. Select branches and worktrees
  # -----------------------------
  local selected=()
  local preselect_count=0 entry
  for entry in "${sorted[@]}"; do
    [[ "${entry%%"$sep"*}" == "1" ]] && preselect_count=$((preselect_count + 1))
  done

  # "  - branch (with worktree path)" for each selected entry
  _cleanup_print_selected() {
    local entry
    for entry in "${selected[@]}"; do
      IFS="$sep" read -r preselect label ts branch rel email unpushed wt_path wt_note oid name <<< "$entry"
      if [[ -z "$branch" ]]; then
        echo "  - worktree $wt_path"
      else
        echo "  - $branch${wt_path:+ (with worktree $wt_path)}$([[ "$branch" == "$current_branch" ]] && echo " (current branch)")"
      fi
    done | gb_sanitize
  }

  if [[ "$interactive" == false ]]; then
    for entry in "${sorted[@]}"; do
      [[ "${entry%%"$sep"*}" == "1" ]] && selected+=("$entry")
    done
    if [[ ${#selected[@]} -eq 0 ]]; then
      echo "Nothing to clean up (nothing pre-selected)."
      return 0
    fi
    if [[ "$dry_run" == true ]]; then
      echo "Would delete ${#selected[@]} branch(es) or worktree(s):"
      _cleanup_print_selected
      return 0
    fi
  else
    # Row: text, index in sorted, commit, title for the preview, worktree path
    local abort_label="✖ Abort" list="" display note row title rev
    local max_len=60
    for ((i = 0; i < ${#sorted[@]}; i++)); do
      IFS="$sep" read -r preselect label ts branch rel email unpushed wt_path wt_note oid name <<< "${sorted[i]}"
      if [[ -n "$branch" ]]; then
        display="$branch" title="Branch: $branch" rev="refs/heads/$branch"
      else
        display="${wt_path##*/}" title="Worktree without a branch" rev="$oid"
      fi
      if [[ ${#display} -gt $max_len ]]; then
        display="${display:0:$((max_len - 3))}..."
      fi
      note=""
      [[ "$unpushed" != "0" ]] && note="  ($unpushed unpushed)"
      [[ -n "$branch" && "$branch" == "$current_branch" ]] && note+="  (current)"
      [[ -n "$wt_path" ]] && note+="  (worktree${wt_note:+: $wt_note})"
      printf -v row "%-9s %-${max_len}s  %s%s" "[$label]" "$display" "$rel" "$note"
      list+="$row$tab$i$tab$rev$tab$title$tab$wt_path$nl"
    done
    list+="$abort_label$tab"

    # Toggle the first N (pre-selected) items once the list is loaded
    local toggle_sequence="first"
    for ((i = 0; i < preselect_count; i++)); do
      toggle_sequence+="+toggle+down"
    done
    toggle_sequence+="+first"

    local selection
    selection=$(run_fzf \
        --prompt="Local branches and worktrees to clean up > " \
        -i \
        --reverse \
        --border \
        --header="[TAB] toggle | [Enter] delete selected | [ESC] exit
${#sorted[@]} entries, $preselect_count pre-selected" \
        --multi \
        --delimiter=$'\t' \
        --with-nth=1 \
        --preview='
            rev=$(printf "%s" {} | cut -f3)
            if [[ -z "$rev" ]]; then echo "Exit without action"; exit 0; fi
            printf "%s" {} | cut -f4
            worktree=$(printf "%s" {} | cut -f5-)
            if [[ -n "$worktree" ]]; then
                echo "Worktree: $worktree"
                [[ -e "$worktree/.git" ]] && git -C "$worktree" status --short 2>/dev/null | head -n 20
            fi
            echo
            unpushed=$(git log --oneline --color=$GB_COLOR "$rev" --not --remotes 2>/dev/null)
            if [[ -n "$unpushed" ]]; then
                echo "Commits that are not in a remote branch:"
                echo "$unpushed"
                echo
            fi
            echo "Recent commits:"
            git log --oneline --color=$GB_COLOR -n 15 "$rev" -- 2>/dev/null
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
      i=$(printf '%s' "$line" | cut -f2)
      [[ -n "$i" ]] && selected+=("${sorted[i]}")
    done <<< "$selection"

    if [[ ${#selected[@]} -eq 0 ]]; then
      echo "Aborted."
      return 0
    fi
  fi

  # -----------------------------
  # 5. Confirm and delete
  # -----------------------------
  local need_switch=false only_merged=true
  for entry in "${selected[@]}"; do
    IFS="$sep" read -r preselect label ts branch rel email unpushed wt_path wt_note oid name <<< "$entry"
    [[ -n "$branch" && "$branch" == "$current_branch" ]] && need_switch=true
    [[ "$label" == "MERGED" ]] || only_merged=false
  done
  echo "Selected to delete:"
  _cleanup_print_selected
  if [[ "$need_switch" == true ]]; then
    echo "Will switch to '$base_branch' first."
  fi

  local default="n"
  [[ "$only_merged" == true ]] && default="y"
  if ! gb_confirm "Delete these ${#selected[@]} local branch(es) or worktree(s)?" "$default"; then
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

  local refused=() out changes count
  for entry in "${selected[@]}"; do
    IFS="$sep" read -r preselect label ts branch rel email unpushed wt_path wt_note oid name <<< "$entry"
    if [[ -n "$wt_path" ]]; then
      if [[ "$wt_note" == "main worktree" || "$wt_note" == "contains another worktree" ]]; then
        print_warning "Skipped ${branch:-$wt_path}: the worktree $wt_path can't be removed ($wt_note)"
        continue
      fi
      # The worktree is the only thing that keeps these commits
      if [[ -z "$branch" && "$unpushed" != "0" ]] &&
         [[ -n "$(git rev-list -n 1 "$oid" --not --remotes --branches 2>/dev/null)" ]]; then
        print_warning "$wt_path has commits that are on no branch. Removing it loses them:"
        git log --oneline -n 5 "$oid" --not --remotes --branches 2>/dev/null | gb_sanitize | sed 's/^/      /'
        if ! gb_confirm --strict "Remove this worktree?" n; then
          echo "Kept: $wt_path" | gb_sanitize
          continue
        fi
      fi
      # Without --force, git refuses when there are changes or untracked files
      # (the setting: also when the user's config hides untracked files)
      # LC_ALL=C: the English message is matched below
      if out=$(LC_ALL=C git -c status.showUntrackedFiles=normal worktree remove "$wt_path" 2>&1); then
        print_success "Removed worktree $wt_path"
      elif [[ "$out" == *"contains modified or untracked files"* ]]; then
        print_warning "$wt_path has changes that are not committed. Removing it loses them:"
        changes=$(git -C "$wt_path" status --short --untracked-files=normal 2>/dev/null)
        printf '%s\n' "$changes" | head -n 10 | gb_sanitize | sed 's/^/      /'
        count=$(printf '%s\n' "$changes" | wc -l)
        [[ "$count" -gt 10 ]] && echo "      ... and $((count - 10)) more"
        if ! gb_confirm --strict "Force-remove this worktree?" n; then
          echo "Kept: ${branch:+$branch, }$wt_path" | gb_sanitize
          continue
        fi
        if ! out=$(git worktree remove --force "$wt_path" 2>&1); then
          _cleanup_report_failure "worktree $wt_path" "$out"
          continue
        fi
        print_success "Force-removed worktree $wt_path"
      else
        _cleanup_report_failure "worktree $wt_path" "$out"
        continue
      fi
      [[ -z "$branch" ]] && continue
    fi
    if [[ "$label" == "MERGED" ]]; then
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
