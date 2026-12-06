#!/usr/bin/env bash
# Common utilities for gitbash commands.
# Commands always run in a bash subprocess (bash 3.2+), started by bin/gitbash.

# Only load once, even if several command files source this file.
if [[ -n "${_GB_UTILS_LOADED:-}" ]]; then
    # shellcheck disable=SC2317  # exit only runs when executed instead of sourced
    return 0 2>/dev/null || exit 0
fi
_GB_UTILS_LOADED=1

# =============================================================================
# Platform
# =============================================================================

# Git Bash (MSYS2) or Cygwin on Windows
gb_is_windows() {
    case "${OSTYPE:-}" in
        msys*|cygwin*) return 0 ;;
    esac
    return 1
}

# Linux in WSL
_gb_is_wsl() {
    [[ -n "${WSL_DISTRO_NAME:-}" || -n "${WSL_INTEROP:-}" ]]
}

# On Windows, fzf runs previews with bash and quotes {} for it since 0.54
if gb_is_windows; then
    GB_FZF_MIN_VERSION="0.54.0"
else
    GB_FZF_MIN_VERSION="0.36.0"
fi

# =============================================================================
# Output
# =============================================================================

# Colors only when writing to a terminal and NO_COLOR is not set
_gb_color_ok() {
    [[ -z "${NO_COLOR:-}" && -t "$1" ]]
}

# NO_COLOR (https://no-color.org): a non-empty value turns off all colors.
# GB_COLOR is the --color value for git and bat in fzf previews; run_fzf
# passes it to fzf, whose previews run in a separate bash.
if [[ -n "${NO_COLOR:-}" ]]; then
    GB_COLOR="never"
    # Also for git's own output (added to any GIT_CONFIG_* entries already set)
    _gb_n="${GIT_CONFIG_COUNT:-0}"
    export "GIT_CONFIG_KEY_$_gb_n=color.ui" "GIT_CONFIG_VALUE_$_gb_n=never"
    export GIT_CONFIG_COUNT=$((_gb_n + 1))
    unset _gb_n
else
    GB_COLOR="always"
fi

# Remove terminal control characters from text read from stdin: C0 controls
# except tab and newline (ESC, BEL, CR, ...), DEL, and C1 controls in UTF-8.
# Commit messages, file names, branch names and config lines come from
# repositories and could otherwise change the clipboard or fake output.
gb_sanitize() {
    local c1
    c1=$(printf '\302[\200-\237]')
    LC_ALL=C tr -d '\000-\010\013-\037\177' | LC_ALL=C sed "s/$c1//g"
}

_gb_print() {
    local fd="$1" color="$2" symbol="$3" text
    shift 3
    text=$(printf '%s' "$*" | gb_sanitize)
    if _gb_color_ok "$fd"; then
        printf '\033[%sm%s\033[0m %s\n' "$color" "$symbol" "$text" >&"$fd"
    else
        printf '%s %s\n' "$symbol" "$text" >&"$fd"
    fi
}

print_success() { _gb_print 1 "0;32" "✓" "$@"; }
print_info()    { _gb_print 1 "0;34" "ℹ" "$@"; }
print_warning() { _gb_print 2 "0;33" "⚠" "$@"; }
print_error()   { _gb_print 2 "0;31" "✗" "$@"; }

# Print help text from stdin, coloring the section headings
# ("Options:", "See also:", ...) and the "Usage:" label.
gb_help() {
    if ! _gb_color_ok 1; then
        cat
        return 0
    fi
    local h=$'\033[1;38;5;209m' r=$'\033[0m' line
    local heading='^[A-Z][A-Za-z ()]*:$'
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ $heading ]]; then
            printf '%s%s%s\n' "$h" "$line" "$r"
        elif [[ "$line" == "Usage: "* ]]; then
            printf '%sUsage:%s%s\n' "$h" "$r" "${line#Usage:}"
        else
            printf '%s\n' "$line"
        fi
    done
}

# =============================================================================
# Prompts
# =============================================================================

# Read a line into a variable. Returns non-zero on EOF.
# Usage: prompt_read "prompt text" variable_name
prompt_read() {
    local __prompt="$1" __var="$2" __value=""
    printf '%s' "$__prompt" >&2
    if IFS= read -r __value; then
        printf -v "$__var" '%s' "$__value"
        return 0
    fi
    printf -v "$__var" '%s' "$__value"
    echo >&2
    return 1
}

# Yes/no question. Returns 0 for yes, 1 for no. EOF or Enter picks the default.
# GITBASH_ASSUME_YES=1 (set by --yes flags and passed on to commands run from
# a command) answers yes, unless --strict is given.
# Usage: gb_confirm [--strict] "Question?" y|n
gb_confirm() {
    local strict=false
    if [[ "$1" == "--strict" ]]; then
        strict=true
        shift
    fi
    local question="$1" default="${2:-n}" hint answer
    if [[ "$strict" == false && "${GITBASH_ASSUME_YES:-}" == "1" ]]; then
        return 0
    fi
    if [[ "$default" == "y" ]]; then hint="Y/n"; else hint="y/N"; fi
    while true; do
        prompt_read "$question ($hint): " answer || answer=""
        case "$answer" in
            "") [[ "$default" == "y" ]]; return ;;
            [yY]|[yY][eE][sS]) return 0 ;;
            [nN]|[nN][oO]) return 1 ;;
            *) echo "Please answer y or n." >&2 ;;
        esac
    done
}

# Single-letter choice. EOF or Enter picks the default letter.
# Usage: gb_choice var_name "Question [a]/[b]?" "ab" "a"
gb_choice() {
    local __var="$1" question="$2" letters="$3" default="$4" __ans
    while true; do
        prompt_read "$question " __ans || __ans=""
        __ans=$(printf '%s' "${__ans:0:1}" | tr '[:upper:]' '[:lower:]')
        [[ -z "$__ans" ]] && __ans="$default"
        if [[ -n "$__ans" && "$letters" == *"$__ans"* ]]; then
            printf -v "$__var" '%s' "$__ans"
            return 0
        fi
        echo "Please answer one of: $(printf '%s' "$letters" | sed 's/./& /g')" >&2
    done
}

# =============================================================================
# Configuration (parsed, never sourced)
# =============================================================================

GB_CONFIG_KEYS="GITBASH_CREATE_BRANCH_PREFIX GITBASH_FEATURE_BRANCH_PREFIX GITBASH_MERGE_COMMAND \
GITBASH_CREATE_NO_ISSUE_PARSING GITBASH_CREATE_ISSUE_PARSING_FALLBACK GITBASH_CREATE_AUTO_PUSH \
GITBASH_THEME GITBASH_STALE_MONTHS GITBASH_CLEANUP_DAYS GITBASH_PROTECTED_BRANCHES \
GITBASH_BASE_BRANCH GITBASH_REMOTE GITBASH_NO_UPDATE_CHECKS GITBASH_RESET_KEEP GITBASH_HOSTING"

_gb_config_key_allowed() {
    [[ " $GB_CONFIG_KEYS " == *" $1 "* ]]
}

# Print the valid KEY=value entries of a config file, one per line.
# Nothing in the file is executed or expanded.
# Usage: _gb_config_entries <file> [warn]
_gb_config_entries() {
    local file="$1" warn="${2:-}" line key value n=0
    local re_assign='^[[:space:]]*(export[[:space:]]+)?(GITBASH_[A-Z_]+)=(.*)$'
    local re_dq='^"([^"$`\\]*)"[[:space:]]*(#.*)?$'
    local re_sq="^'([^']*)'[[:space:]]*(#.*)?\$"
    local re_bare='^([^[:space:]#"'"'"'$`\\]*)[[:space:]]*(#.*)?$'
    [[ -f "$file" && -r "$file" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        n=$((n + 1))
        line="${line%$'\r'}"
        # Skip blank lines and comments
        [[ "$line" =~ ^[[:space:]]*(#.*)?$ ]] && continue
        if ! [[ "$line" =~ $re_assign ]]; then
            [[ -n "$warn" ]] && print_warning "$file:$n: ignored (config files are no longer executed): $line"
            continue
        fi
        key="${BASH_REMATCH[2]}"
        value="${BASH_REMATCH[3]}"
        if [[ "$value" =~ $re_dq || "$value" =~ $re_sq || "$value" =~ $re_bare ]]; then
            value="${BASH_REMATCH[1]}"
        else
            [[ -n "$warn" ]] && print_warning "$file:$n: ignored $key (value must be a plain string without \$, \`, \\ or quotes)"
            continue
        fi
        if ! _gb_config_key_allowed "$key"; then
            [[ -n "$warn" ]] && print_warning "$file:$n: ignored unknown setting $key"
            continue
        fi
        printf '%s=%s\n' "$key" "$value"
    done < "$file"
}

gb_global_config_file() { echo "$HOME/.gitbashrc"; }

# Load ~/.gitbashrc, then <repo>/.gitbashrc, then <repo>/.gitbashrc-user.
# A .gitbashrc-user that is tracked by git is treated like .gitbashrc.
# A setting that is already set (and not empty) in the environment wins over
# all files: GITBASH_BASE_BRANCH=develop gitbash update
gb_load_config() {
    local repo_root="" file scope key value env_keys=" "
    for key in $GB_CONFIG_KEYS; do
        [[ -n "${!key:-}" ]] && env_keys+="$key "
    done
    repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || repo_root=""
    for scope in global local user; do
        case "$scope" in
            global) file=$(gb_global_config_file) ;;
            local) [[ -n "$repo_root" ]] || continue; file="$repo_root/.gitbashrc" ;;
            user)
                [[ -n "$repo_root" ]] || continue
                file="$repo_root/.gitbashrc-user"
                # A committed .gitbashrc-user came with the repository: as untrusted as .gitbashrc
                if git -C "$repo_root" ls-files --error-unmatch -- .gitbashrc-user >/dev/null 2>&1; then
                    scope="local"
                fi
                ;;
        esac
        # A repository's config file must be a file in the repository, not a link to
        # something else on this machine (whose lines would be printed as warnings)
        if [[ "$scope" == "local" && -L "$file" ]]; then
            print_warning "$file: ignored (a symbolic link)"
            continue
        fi
        while IFS='=' read -r key value; do
            [[ -z "$key" ]] && continue
            # A repository cannot choose which program runs, or turn off update checks
            if [[ "$scope" == "local" && ( "$key" == "GITBASH_MERGE_COMMAND" || "$key" == "GITBASH_NO_UPDATE_CHECKS" ) ]]; then
                print_warning "$file: ignored $key (a repository cannot set it; set it in ~/.gitbashrc or an uncommitted .gitbashrc-user)"
                continue
            fi
            # A repository can protect more branches, but not unprotect yours
            if [[ "$scope" == "local" && "$key" == "GITBASH_PROTECTED_BRANCHES" ]]; then
                value="${GITBASH_PROTECTED_BRANCHES:-main master develop release/*} $value"
            elif [[ "$env_keys" == *" $key "* ]]; then
                continue
            fi
            printf -v "$key" '%s' "$value"
        done < <(_gb_config_entries "$file" warn)
    done
    _gb_normalize_config
}

# Apply defaults and validate values
_gb_normalize_config() {
    # Branch prefix, with backward compatibility for GITBASH_FEATURE_BRANCH_PREFIX
    if [[ -z "${GITBASH_CREATE_BRANCH_PREFIX:-}" && -n "${GITBASH_FEATURE_BRANCH_PREFIX:-}" ]]; then
        GITBASH_CREATE_BRANCH_PREFIX="${GITBASH_FEATURE_BRANCH_PREFIX#feature/}"
    fi
    GITBASH_CREATE_BRANCH_PREFIX="${GITBASH_CREATE_BRANCH_PREFIX:-}"
    GITBASH_CREATE_BRANCH_PREFIX="${GITBASH_CREATE_BRANCH_PREFIX%/}"

    GITBASH_MERGE_COMMAND="${GITBASH_MERGE_COMMAND:-fork}"
    GITBASH_CREATE_ISSUE_PARSING_FALLBACK="${GITBASH_CREATE_ISSUE_PARSING_FALLBACK:-NOISSUE}"
    GITBASH_PROTECTED_BRANCHES="${GITBASH_PROTECTED_BRANCHES:-main master develop release/*}"
    GITBASH_BASE_BRANCH="${GITBASH_BASE_BRANCH:-}"
    GITBASH_RESET_KEEP="${GITBASH_RESET_KEEP:-}"

    case "${GITBASH_CREATE_NO_ISSUE_PARSING:-no}" in
        yes|no) GITBASH_CREATE_NO_ISSUE_PARSING="${GITBASH_CREATE_NO_ISSUE_PARSING:-no}" ;;
        *) print_warning "Invalid GITBASH_CREATE_NO_ISSUE_PARSING '$GITBASH_CREATE_NO_ISSUE_PARSING', using 'no'."
           GITBASH_CREATE_NO_ISSUE_PARSING="no" ;;
    esac
    case "${GITBASH_CREATE_AUTO_PUSH:-yes}" in
        yes|no) GITBASH_CREATE_AUTO_PUSH="${GITBASH_CREATE_AUTO_PUSH:-yes}" ;;
        *) print_warning "Invalid GITBASH_CREATE_AUTO_PUSH '$GITBASH_CREATE_AUTO_PUSH', using 'yes'."
           GITBASH_CREATE_AUTO_PUSH="yes" ;;
    esac
    case "${GITBASH_THEME:-auto}" in
        auto|dark|light) GITBASH_THEME="${GITBASH_THEME:-auto}" ;;
        *) print_warning "Invalid GITBASH_THEME '$GITBASH_THEME', using 'auto'."
           GITBASH_THEME="auto" ;;
    esac
    case "${GITBASH_NO_UPDATE_CHECKS:-no}" in
        yes|1|true) GITBASH_NO_UPDATE_CHECKS="yes" ;;
        no|0|false) GITBASH_NO_UPDATE_CHECKS="no" ;;
        *) print_warning "Invalid GITBASH_NO_UPDATE_CHECKS '$GITBASH_NO_UPDATE_CHECKS', using 'no'."
           GITBASH_NO_UPDATE_CHECKS="no" ;;
    esac
    case "${GITBASH_HOSTING:-auto}" in
        auto|github|gitlab|bitbucket|azure) GITBASH_HOSTING="${GITBASH_HOSTING:-auto}" ;;
        *) print_warning "Invalid GITBASH_HOSTING '$GITBASH_HOSTING', using 'auto'."
           GITBASH_HOSTING="auto" ;;
    esac
    if ! [[ "${GITBASH_STALE_MONTHS:-3}" =~ ^[1-9][0-9]*$ ]]; then
        print_warning "Invalid GITBASH_STALE_MONTHS '$GITBASH_STALE_MONTHS', using 3."
        GITBASH_STALE_MONTHS=3
    fi
    GITBASH_STALE_MONTHS="${GITBASH_STALE_MONTHS:-3}"
    if ! [[ "${GITBASH_CLEANUP_DAYS:-7}" =~ ^[1-9][0-9]*$ ]]; then
        print_warning "Invalid GITBASH_CLEANUP_DAYS '$GITBASH_CLEANUP_DAYS', using 7."
        GITBASH_CLEANUP_DAYS=7
    fi
    GITBASH_CLEANUP_DAYS="${GITBASH_CLEANUP_DAYS:-7}"
    # Values reach git as arguments: a leading '-' would be read as an option
    if [[ -n "$GITBASH_BASE_BRANCH" ]] && ! _gb_valid_branch_name "$GITBASH_BASE_BRANCH"; then
        print_warning "Invalid GITBASH_BASE_BRANCH '$GITBASH_BASE_BRANCH', detecting the base branch instead."
        GITBASH_BASE_BRANCH=""
    fi
    if ! [[ "${GITBASH_REMOTE:-origin}" =~ ^[A-Za-z0-9._][A-Za-z0-9._-]*$ ]]; then
        print_warning "Invalid GITBASH_REMOTE '$GITBASH_REMOTE', using 'origin'."
        GITBASH_REMOTE="origin"
    fi
    GITBASH_REMOTE="${GITBASH_REMOTE:-origin}"
}

# =============================================================================
# Requirements
# =============================================================================

require_git_repo() {
    if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        return 0
    fi
    print_error "Not inside a git repository."
    return 1
}

# Returns 0 if version $1 >= version $2 (dotted numbers)
_gb_version_ge() {
    local IFS=.
    local -a a b
    read -r -a a <<< "$1"
    read -r -a b <<< "$2"
    local i x y
    for i in 0 1 2; do
        x="${a[$i]:-0}"; y="${b[$i]:-0}"
        x="${x%%[!0-9]*}"; y="${y%%[!0-9]*}"
        x="${x:-0}"; y="${y:-0}"
        if (( 10#$x > 10#$y )); then return 0; fi
        if (( 10#$x < 10#$y )); then return 1; fi
    done
    return 0
}

# Check that fzf is installed and recent enough
require_fzf() {
    if ! command -v fzf >/dev/null 2>&1; then
        if gb_is_windows; then
            print_error "fzf is not installed. Install it with 'winget install junegunn.fzf'."
        else
            print_error "fzf is not installed. Install it with 'brew install fzf' (macOS) or 'sudo apt install fzf' (Debian/Ubuntu)."
        fi
        return 1
    fi
    local version
    version=$(fzf --version 2>/dev/null | awk '{print $1}')
    if ! _gb_version_ge "$version" "$GB_FZF_MIN_VERSION"; then
        print_error "fzf $version is too old; gitbash needs fzf $GB_FZF_MIN_VERSION or newer."
        return 1
    fi
    return 0
}

# Run fzf isolated from the user's fzf defaults (which can change the output
# format), with previews and reloads executed by bash.
run_fzf() {
    local bash_path
    bash_path=$(command -v bash)
    # GITBASH_NESTED: bindings that run gitbash (e.g. switch's Del) are nested runs
    FZF_DEFAULT_OPTS="" FZF_DEFAULT_OPTS_FILE="" SHELL="$bash_path" GB_COLOR="$GB_COLOR" \
        GITBASH_NESTED=1 GITBASH_ASSUME_YES="${GITBASH_ASSUME_YES:-}" fzf "$@"
}

# =============================================================================
# Git helpers
# =============================================================================

gb_remote() {
    echo "${GITBASH_REMOTE:-origin}"
}

# Current branch name; fails on detached HEAD. Not --short: with a tag of the
# same name, that prints "heads/<branch>".
gb_current_branch() {
    local ref
    ref=$(git symbolic-ref --quiet HEAD 2>/dev/null) || return 1
    echo "${ref#refs/heads/}"
}

# Returns 0 if $1 is a valid branch name that can't be mistaken for an option.
# (git itself accepts refs like "refs/heads/--output=file", so check the dash too.)
_gb_valid_branch_name() {
    [[ -n "$1" && "$1" != -* ]] && git check-ref-format "refs/heads/$1" >/dev/null 2>&1
}

# Detect the base branch: GITBASH_BASE_BRANCH, <remote>/HEAD, main, master.
# The result is passed to git as an argument: names from a committed .gitbashrc
# or from the remote are only used when valid.
gb_base_branch() {
    local remote branch
    remote=$(gb_remote)
    if [[ -n "${GITBASH_BASE_BRANCH:-}" ]] && _gb_valid_branch_name "$GITBASH_BASE_BRANCH"; then
        echo "$GITBASH_BASE_BRANCH"
        return 0
    fi
    # Full ref name: --short would give "remotes/origin/main" when a tag "origin/main" exists.
    # The branch it names must still exist: after the default branch was renamed
    # on the remote, <remote>/HEAD keeps pointing at the old, pruned name.
    if branch=$(git symbolic-ref --quiet "refs/remotes/$remote/HEAD" 2>/dev/null) &&
       [[ "$branch" == "refs/remotes/$remote/"* ]] &&
       _gb_valid_branch_name "${branch#"refs/remotes/$remote/"}" &&
       git show-ref --verify --quiet "$branch"; then
        echo "${branch#"refs/remotes/$remote/"}"
        return 0
    fi
    for branch in main master; do
        if git show-ref --verify --quiet "refs/remotes/$remote/$branch"; then
            echo "$branch"
            return 0
        fi
    done
    for branch in main master; do
        if git show-ref --verify --quiet "refs/heads/$branch"; then
            echo "$branch"
            return 0
        fi
    done
    return 1
}

# Ask the remote for its default branch, fetch it and store it as <remote>/HEAD.
# For when the stored one is outdated: the default branch was renamed or changed.
# Prints the branch name. Fails when GITBASH_BASE_BRANCH is set (nothing to
# detect) or the remote can't be reached. Needs the network.
gb_refresh_base_branch() {
    local remote line branch
    [[ -z "${GITBASH_BASE_BRANCH:-}" ]] || return 1
    remote=$(gb_remote)
    # First line: "ref: refs/heads/<branch>\tHEAD"
    line=$(git ls-remote --symref "$remote" HEAD 2>/dev/null | head -n 1)
    [[ "$line" == "ref: refs/heads/"*$'\t'HEAD ]] || return 1
    branch="${line#ref: refs/heads/}"
    branch="${branch%$'\t'HEAD}"
    _gb_valid_branch_name "$branch" || return 1
    git fetch --quiet "$remote" "+refs/heads/$branch:refs/remotes/$remote/$branch" 2>/dev/null || return 1
    git symbolic-ref "refs/remotes/$remote/HEAD" "refs/remotes/$remote/$branch" 2>/dev/null || return 1
    echo "$branch"
}

# Subject of a merge commit for merging a remote-tracking ref, like git's own
# ("Merge remote-tracking branch 'origin/main' into feature/x"). git would put
# the full ref name there, because gitbash passes full ref names to it.
# Usage: gb_merge_message <full ref>
gb_merge_message() {
    local into
    into=$(gb_current_branch) || into=""
    echo "Merge remote-tracking branch '$(gb_ref_short "$1")'${into:+ into $into}"
}

# The ref to compare against, as a full ref name: refs/remotes/<remote>/<base>
# if it exists, else refs/heads/<base>. Never a short name like origin/main:
# git resolves those to a tag of the same name first, and tags come from the remote.
gb_base_ref() {
    local base="$1" remote
    remote=$(gb_remote)
    if git show-ref --verify --quiet "refs/remotes/$remote/$base"; then
        echo "refs/remotes/$remote/$base"
    else
        echo "refs/heads/$base"
    fi
}

# Short name of a full ref, for messages: refs/remotes/origin/main -> origin/main
gb_ref_short() {
    local ref="${1#refs/remotes/}"
    echo "${ref#refs/heads/}"
}

# git fetch --prune, printing git's error on failure. Prune deletes all stale
# refs in one transaction, so two that differ only in case (feature/x,
# Feature/x) lock the same file on a case-insensitive file system: delete the
# one git names on its own and retry.
# Usage: gb_git_fetch_prune <remote>
gb_git_fetch_prune() {
    local remote="$1" err ref tries=0
    while ! err=$(git fetch --prune --quiet "$remote" 2>&1 >/dev/null); do
        ref=$(printf '%s\n' "$err" | sed -n "s/^error: could not delete references: cannot lock ref '\(refs\/remotes\/[^']*\)'.*/\1/p" | head -n 1)
        if [[ -z "$ref" ]] || (( ++tries > 20 )) || ! git update-ref -d "$ref" 2>/dev/null; then
            printf '%s\n' "$err" >&2
            return 1
        fi
    done
    # The default branch was renamed and its old name pruned: ask for the new one
    if ref=$(git symbolic-ref --quiet "refs/remotes/$remote/HEAD" 2>/dev/null) &&
       ! git show-ref --verify --quiet "$ref"; then
        git remote set-head "$remote" --auto >/dev/null 2>&1
    fi
    return 0
}

# Fetch all branches of the remote and prune deleted ones, for commands that
# can go on with local data. On failure, warns with git's own error.
# git fails when a single ref can't be updated, even if all others were: on a
# case-insensitive file system (macOS, Windows) it does so on every fetch when
# the remote has branches whose names differ only in case (Feature/x, feature/x).
# Usage: gb_fetch_prune <remote> [--silent]
gb_fetch_prune() {
    local remote="$1" silent="${2:-}" err refs
    err=$(gb_git_fetch_prune "$remote" 2>&1) && return 0
    [[ "$silent" == "--silent" ]] && return 1

    refs=$(printf '%s\n' "$err" | sed -n "s/^error: cannot lock ref 'refs\/remotes\/\([^']*\)'.*/\1/p" | sort -u)
    if [[ -n "$refs" ]]; then
        print_warning "Fetch could not update $(printf '%s\n' "$refs" | paste -sd ' ' -); all other branches were updated."
        if [[ "$(git config --bool core.ignoreCase 2>/dev/null)" == "true" ]]; then
            print_info "The remote probably has branches whose names differ only in case, which this file system can't keep apart. Delete or rename one of them on the remote, or store refs case-sensitively with 'git refs migrate --ref-format=reftable' (git 2.46+)."
        fi
    else
        print_warning "Fetch failed; continuing with local data."
    fi
    printf '%s\n' "$err" | gb_sanitize | grep -v '^[[:space:]]*$' | head -n 5 | sed 's/^/    /' >&2
    return 1
}

# Fetch the current branch's upstream and, if it has new commits, offer to
# fast-forward. Returns 1 only when the fast-forward fails.
gb_offer_fast_forward() {
    local branch upstream_remote upstream_merge behind
    branch=$(gb_current_branch) || return 0
    upstream_remote=$(git config "branch.$branch.remote" 2>/dev/null) || return 0
    upstream_merge=$(git config "branch.$branch.merge" 2>/dev/null) || return 0
    git fetch --quiet "$upstream_remote" "$upstream_merge" 2>/dev/null || return 0
    behind=$(git rev-list --count "HEAD..@{upstream}" 2>/dev/null) || return 0
    if [[ "$behind" -gt 0 ]]; then
        print_warning "Branch is $behind commit(s) behind its upstream."
        if gb_confirm "Fast-forward to the latest changes?" y; then
            if git merge --ff-only --quiet "@{upstream}"; then
                print_success "Up to date."
            else
                print_error "Could not fast-forward (you have local commits or changes). Run 'git pull' to reconcile."
                return 1
            fi
        fi
    fi
    return 0
}

# Returns 0 if the branch is protected (base branch or GITBASH_PROTECTED_BRANCHES).
# Set GB_BASE beforehand to avoid detecting the base branch on every call.
gb_is_protected() {
    local branch="$1" base="${GB_BASE:-}" pattern
    [[ -z "$base" ]] && base=$(gb_base_branch 2>/dev/null)
    [[ -n "$base" && "$branch" == "$base" ]] && return 0
    # Split the setting once: this runs for every branch of a list
    local setting="${GITBASH_PROTECTED_BRANCHES:-main master develop release/*}"
    if [[ "${_GB_PROTECTED_SETTING-}" != "$setting" ]]; then
        IFS=' ,' read -r -a _GB_PROTECTED_PATTERNS <<< "$setting"
        _GB_PROTECTED_SETTING="$setting"
    fi
    for pattern in ${_GB_PROTECTED_PATTERNS[@]+"${_GB_PROTECTED_PATTERNS[@]}"}; do
        # shellcheck disable=SC2053  # pattern is a glob on purpose
        [[ "$branch" == $pattern ]] && return 0
    done
    return 1
}

# Run another gitbash command (same installation). GITBASH_NESTED and
# GITBASH_ASSUME_YES (set by -y) are passed only to it, not exported to git
# hooks, editors or merge tools.
gb_run() {
    GITBASH_NESTED=1 GITBASH_ASSUME_YES="${GITBASH_ASSUME_YES:-}" "${GITBASH_BIN:-gitbash}" "$@"
}

# Fetch the current branch, sync with its remote counterpart and push.
# Never rebases or overwrites without asking.
# Usage: gb_sync_and_push [--amend] [--force-with-lease]
gb_sync_and_push() {
    local amend=false force=false arg
    for arg in "$@"; do
        case "$arg" in
            --amend) amend=true ;;
            --force-with-lease) force=true ;;
        esac
    done

    local remote branch
    if ! branch=$(gb_current_branch); then
        print_error "Detached HEAD: check out a branch before pushing."
        return 1
    fi

    # Push to the branch's upstream (e.g. a fork, or a different name on the remote),
    # else to <GITBASH_REMOTE>/<branch>. An upstream that is a protected branch (a
    # branch started from origin/main tracks main) is never pushed to.
    local target="$branch" set_upstream=false up_remote up_merge
    remote=$(gb_remote)
    up_remote=$(git config "branch.$branch.remote" 2>/dev/null) || up_remote=""
    up_merge=$(git config "branch.$branch.merge" 2>/dev/null) || up_merge=""
    up_merge="${up_merge#refs/heads/}"
    if [[ -n "$up_remote" && "$up_remote" != "." && "$up_remote" != -* && -n "$up_merge" ]] &&
       git remote get-url "$up_remote" >/dev/null 2>&1 &&
       _gb_valid_branch_name "$up_merge" && ! gb_is_protected "$up_merge"; then
        remote="$up_remote"
        target="$up_merge"
    else
        set_upstream=true
    fi
    if ! git remote get-url "$remote" >/dev/null 2>&1; then
        print_error "No remote '$remote' configured."
        return 1
    fi
    local refspec="$branch" where="$remote"
    if [[ "$target" != "$branch" ]]; then
        refspec="$branch:refs/heads/$target"
        where="$remote/$target"
    fi

    local out
    if ! out=$(git ls-remote --heads "$remote" "refs/heads/$target" 2>&1); then
        print_error "Could not reach '$remote':"
        printf '%s\n' "$out" >&2
        return 1
    fi

    # New branch: first push sets up tracking
    if [[ -z "$out" ]]; then
        print_info "Pushing new branch '$branch' to '$where'..."
        if git push -u "$remote" "$refspec"; then
            print_success "Pushed '$branch' to '$where'."
            return 0
        fi
        print_error "Failed to push '$branch' to '$where'."
        return 1
    fi

    if ! git fetch --quiet "$remote" "+refs/heads/$target:refs/remotes/$remote/$target"; then
        print_error "Failed to fetch '$remote/$target'."
        return 1
    fi

    local local_commit remote_commit
    local_commit=$(git rev-parse HEAD)
    remote_commit=$(git rev-parse "refs/remotes/$remote/$target")

    if [[ "$local_commit" == "$remote_commit" ]]; then
        print_info "'$remote/$target' is already up to date."
        return 0
    fi

    local push_args=()
    if [[ "$set_upstream" == true ]]; then
        push_args+=("-u")
    fi

    if git merge-base --is-ancestor "$remote_commit" "$local_commit"; then
        : # Ahead of the remote: plain push
    elif git merge-base --is-ancestor "$local_commit" "$remote_commit"; then
        print_info "'$remote/$target' has new commits. Fast-forwarding..."
        if git merge --ff-only --quiet "refs/remotes/$remote/$target"; then
            print_success "Up to date with '$remote/$target'. Nothing to push."
            return 0
        fi
        print_error "Fast-forward failed."
        return 1
    else
        local ahead behind
        ahead=$(git rev-list --count "$remote_commit..$local_commit")
        behind=$(git rev-list --count "$local_commit..$remote_commit")
        if [[ "$amend" == true || "$force" == true ]]; then
            print_warning "'$remote/$target' differs from your rewritten branch ($ahead local vs $behind remote commit(s))."
            if gb_confirm --strict "Overwrite '$remote/$target' with your version (push --force-with-lease)?" n; then
                if git push "${push_args[@]+"${push_args[@]}"}" --force-with-lease="refs/heads/$target:$remote_commit" "$remote" "$refspec"; then
                    print_success "Force-pushed '$branch' to '$where'."
                    return 0
                fi
                print_error "Force push failed (someone else may have pushed in the meantime)."
                return 1
            fi
            print_info "Not pushed."
            return 1
        fi

        print_warning "Your branch and '$remote/$target' have diverged ($ahead local, $behind remote commit(s))."
        local choice
        gb_choice choice "[r]ebase onto '$remote/$target', [m]erge it, or [a]bort? (r/m/A):" "rma" "a"
        case "$choice" in
            r)
                if ! git rebase --rebase-merges "refs/remotes/$remote/$target"; then
                    print_error "Rebase stopped. Resolve the conflicts and run 'git rebase --continue', or 'git rebase --abort'."
                    return 1
                fi
                ;;
            m)
                if ! git merge --no-edit -m "$(gb_merge_message "refs/remotes/$remote/$target")" "refs/remotes/$remote/$target"; then
                    print_error "Merge stopped. Resolve the conflicts and commit, or run 'git merge --abort'."
                    return 1
                fi
                ;;
            *)
                print_info "Not pushed."
                return 1
                ;;
        esac
    fi

    print_info "Pushing '$branch' to '$where'..."
    if git push "${push_args[@]+"${push_args[@]}"}" "$remote" "$refspec"; then
        print_success "Pushed '$branch' to '$where'."
        return 0
    fi
    print_error "Failed to push '$branch' to '$where'."
    return 1
}

# =============================================================================
# Previews
# =============================================================================

# Command that colors a diff read from stdin (delta if installed and colors are on)
gb_diff_pager() {
    if [[ "$GB_COLOR" == "always" ]] && command -v delta >/dev/null 2>&1; then
        case "${GITBASH_THEME:-auto}" in
            dark) echo "delta --dark" ;;
            light) echo "delta --light" ;;
            *) echo "delta" ;;
        esac
    else
        echo "cat"
    fi
}

# Command that shows a file with syntax highlighting (bat if installed)
gb_bat_cmd() {
    local bat=""
    if command -v bat >/dev/null 2>&1; then
        bat="bat"
    elif command -v batcat >/dev/null 2>&1; then
        bat="batcat"
    fi
    if [[ -z "$bat" ]]; then
        echo "cat"
        return 0
    fi
    case "${GITBASH_THEME:-auto}" in
        dark) echo "$bat --color=$GB_COLOR --style=numbers --theme=Dracula" ;;
        light) echo "$bat --color=$GB_COLOR --style=numbers --theme=GitHub" ;;
        *) echo "$bat --color=$GB_COLOR --style=numbers" ;;
    esac
}

# =============================================================================
# Misc
# =============================================================================

# JSON-escape a string into a variable (no subshell: fast in loops).
# Usage: gb_json_escape_to <variable> <string>
gb_json_escape_to() {
    local __str="$2"
    # Most strings have nothing to escape
    if [[ "$__str" == *[\"\\$'\n\r\t']* ]]; then
        __str="${__str//\\/\\\\}"
        __str="${__str//\"/\\\"}"
        __str="${__str//$'\n'/\\n}"
        __str="${__str//$'\r'/\\r}"
        __str="${__str//$'\t'/\\t}"
    fi
    printf -v "$1" '%s' "$__str"
}

gb_json_escape() {
    local __out
    gb_json_escape_to __out "$1"
    printf '%s' "$__out"
}

gb_urlencode() {
    local LC_ALL=C
    local str="$1" out="" char code hex i
    for ((i = 0; i < ${#str}; i++)); do
        char="${str:i:1}"
        case "$char" in
            [a-zA-Z0-9._~/-]) out+="$char" ;;
            *)
                # bash 3.2 reads bytes >= 0x80 as negative numbers: keep the low 8 bits
                printf -v code '%d' "'$char"
                printf -v hex '%%%02X' "$((code & 255))"
                out+="$hex"
                ;;
        esac
    done
    printf '%s' "$out"
}

# Convert a remote URL to the repository's web URL (credentials and .git removed).
# Handles https://[user[:token]@]host/path, ssh://[user@]host[:port]/path and user@host:path.
gb_web_url() {
    local url="$1" scheme="https" rest host path
    case "$url" in
        http://*|https://*)
            scheme="${url%%://*}"
            rest="${url#*://}"
            host="${rest%%/*}"
            host="${host##*@}"
            path="${rest#*/}"
            ;;
        ssh://*)
            rest="${url#ssh://}"
            host="${rest%%/*}"
            host="${host##*@}"
            host="${host%%:*}"
            path="${rest#*/}"
            ;;
        *@*:*)
            host="${url%%:*}"
            host="${host##*@}"
            path="${url#*:}"
            ;;
        *)
            return 1
            ;;
    esac
    path="${path%/}"
    path="${path%.git}"
    if [[ -z "$host" || -z "$path" || ( -n "$rest" && "$path" == "$rest" ) ]]; then
        return 1
    fi

    # Azure DevOps SSH: ssh.dev.azure.com:v3/org/project/repo
    if [[ "$host" == "ssh.dev.azure.com" && "$path" == v3/*/*/* ]]; then
        local org project repo
        path="${path#v3/}"
        org="${path%%/*}"; path="${path#*/}"
        project="${path%%/*}"; repo="${path#*/}"
        echo "https://dev.azure.com/$org/$project/_git/$repo"
        return 0
    fi
    echo "$scheme://$host/$path"
}

# Hosting service of a web URL (from gb_web_url): github, gitlab, bitbucket or
# azure. GITBASH_HOSTING overrides the detection, which looks at the host name
# only: a repository called "gitlab-tools" on GitHub is not GitLab. Anything
# unknown counts as GitHub (GitHub Enterprise, and Gitea/Forgejo use its URLs).
gb_hosting() {
    local host
    if [[ "${GITBASH_HOSTING:-auto}" != "auto" ]]; then
        echo "$GITBASH_HOSTING"
        return 0
    fi
    host="${1#*://}"
    host="${host%%/*}"
    host=$(printf '%s' "$host" | tr '[:upper:]' '[:lower:]')
    case "$host" in
        *gitlab*) echo "gitlab" ;;
        bitbucket.org) echo "bitbucket" ;;
        dev.azure.com|*.visualstudio.com) echo "azure" ;;
        *) echo "github" ;;
    esac
}

# A remote URL for messages, without user name and password or token
# (https://user:token@host/path -> https://host/path)
gb_redact_url() {
    printf '%s' "$1" | sed -E 's#^([A-Za-z][A-Za-z0-9+.-]*://)[^/@]*@#\1#'
}

# Open a URL in the browser, or print it if no opener is available
gb_open_url() {
    local url="$1"
    if gb_is_windows && command -v rundll32 >/dev/null 2>&1; then
        # Not cmd's start: it would need & and ^ in the URL escaped
        rundll32 url.dll,FileProtocolHandler "$url"
    elif _gb_is_wsl && command -v wslview >/dev/null 2>&1; then
        wslview "$url"
    elif _gb_is_wsl && command -v rundll32.exe >/dev/null 2>&1; then
        rundll32.exe url.dll,FileProtocolHandler "$url"
    elif command -v open >/dev/null 2>&1 && [[ "$(uname -s)" == "Darwin" ]]; then
        open "$url"
    elif command -v xdg-open >/dev/null 2>&1; then
        xdg-open "$url" >/dev/null 2>&1
    else
        echo "$url"
    fi
}
