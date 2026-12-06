#!/usr/bin/env bats

load helpers/setup

setup() {
    setup_repo
    # An old feature branch and old protected branches on the remote
    local b
    for b in feature/old develop release/1.0; do
        git switch --quiet -c "$b" main
        commit_file "$(echo "$b" | tr '/' '-').txt" "x" "old $b" "2020-01-01T00:00:00"
        git push --quiet -u origin "$b" 2>/dev/null
    done
    git switch --quiet -c feature/new main
    commit_file new.txt "n" "new work"
    git push --quiet -u origin feature/new 2>/dev/null
    git switch --quiet main
}

@test "stale --json lists old branches but never protected ones" {
    run gb stale --json
    [ "$status" -eq 0 ]
    [[ "$output" == *'"name":"feature/old"'* ]] || false
    [[ "$output" != *'"name":"feature/new"'* ]] || false
    [[ "$output" != *'"name":"develop"'* ]] || false
    [[ "$output" != *'"name":"release/1.0"'* ]] || false
    [[ "$output" != *'"name":"main"'* ]]
}

@test "stale --json --all includes recent branches but still no protected ones" {
    run gb stale --json --all
    [[ "$output" == *'"name":"feature/new"'* ]] || false
    [[ "$output" != *'"name":"main"'* ]] || false
    [[ "$output" != *'"name":"develop"'* ]]
}

@test "a committed .gitbashrc can protect more branches, but not unprotect any" {
    echo 'GITBASH_PROTECTED_BRANCHES=" "' > .gitbashrc
    run gb stale --json --all
    [[ "$output" != *'"name":"develop"'* ]] || false
    [[ "$output" != *'"name":"release/1.0"'* ]] || false

    echo 'GITBASH_PROTECTED_BRANCHES="feature/*"' > .gitbashrc
    run gb stale --json --all
    [[ "$output" != *'"name":"develop"'* ]] || false
    [[ "$output" != *'"name":"feature/old"'* ]] || false

    # Your own settings can still change the list
    rm .gitbashrc
    echo 'GITBASH_PROTECTED_BRANCHES="main"' > "$HOME/.gitbashrc"
    run gb stale --json --all
    [[ "$output" == *'"name":"develop"'* ]]
}

@test "shows the author, not the committer (GitHub 'Update branch' merges)" {
    git switch --quiet -c feature/web-merged main
    printf 'w\n' > w.txt
    git add w.txt
    GIT_AUTHOR_NAME="Jane Doe" GIT_AUTHOR_EMAIL="jane@example.com" \
        GIT_COMMITTER_NAME="GitHub" GIT_COMMITTER_EMAIL="noreply@github.com" \
        GIT_AUTHOR_DATE="2020-01-01T00:00:00" GIT_COMMITTER_DATE="2020-01-01T00:00:00" \
        git commit --quiet -m "Merge branch 'main' into feature/web-merged"
    git push --quiet -u origin feature/web-merged 2>/dev/null
    git switch --quiet main
    run gb stale --json
    [[ "$output" == *'"author_email":"jane@example.com","author_name":"Jane Doe","name":"feature/web-merged"'* ]] || false
    [[ "$output" != *'GitHub'* ]]
}

@test "the picker never offers protected branches, even in 'all' mode" {
    run gb stale --all
    ! fzf_input | cut -f2 | grep -qx main
    ! fzf_input | cut -f2 | grep -qx develop
    fzf_input | cut -f2 | grep -qx feature/new
    fzf_args | grep -q "^--bind=ctrl-t:reload"
}

@test "deleting asks first (default no) and then deletes from the remote" {
    export FZF_STUB_STEP="feature/old"
    run gb stale
    [ "$status" -eq 0 ]
    remote_has_branch feature/old

    run gb_input 'y\n' stale
    [ "$status" -eq 0 ]
    ! remote_has_branch feature/old
}

@test "temp files are cleaned up after the picker" {
    local before after
    before=$(find "${TMPDIR:-/tmp}" -maxdepth 1 -newer "$REMOTE" 2>/dev/null | wc -l)
    run gb stale
    [ "$status" -eq 0 ]
    local dir
    dir=$(fzf_args | sed -n 's/^--bind=ctrl-t:reload(bash \(.*\)\/toggle .*/\1/p')
    [ -n "$dir" ]
    [ ! -e "$dir" ]
}

@test "a failed fetch shows git's error" {
    git remote set-url origin "$BATS_TEST_TMPDIR/missing.git"
    run gb stale --json
    [[ "$output" != *"Fetch failed"* ]] || false
    run gb stale
    [[ "$output" == *"Fetch failed; continuing with local data."* ]] || false
    [[ "$output" == *"missing.git"* ]] || false
}

@test "stale --json with --my or a filter lists matching branches only" {
    run gb stale --json --all NEW
    [ "$status" -eq 0 ]
    [[ "$output" == *'"name":"feature/new"'* ]] || false
    [[ "$output" != *'"name":"feature/old"'* ]] || false

    git config user.name "Somebody Else"
    run gb stale --json --all --my
    [ "$output" = "[]" ]
    git config user.name "Test User"
    run gb stale --json --all --my
    [[ "$output" == *'"name":"feature/old"'* && "$output" == *'"name":"feature/new"'* ]]
}

@test "several branches are deleted with one push, each reported" {
    export FZF_STUB_STEP="feature/old;;feature/new"
    GIT_TRACE="$BATS_TEST_TMPDIR/trace" run gb_input 'y\n' stale --all
    [ "$status" -eq 0 ]
    [[ "$output" == *"Deleted origin/feature/old"* && "$output" == *"Deleted origin/feature/new"* ]] || false
    ! remote_has_branch feature/old
    ! remote_has_branch feature/new
    [ "$(grep -c 'git push' "$BATS_TEST_TMPDIR/trace")" = "1" ]
}

@test "a branch the remote refuses to delete is reported, the others are deleted" {
    # The remote rejects deleting feature/old
    cat > "$REMOTE/hooks/update" << 'HOOK'
#!/bin/sh
[ "$1" = "refs/heads/feature/old" ] && { echo "feature/old is locked" >&2; exit 1; }
exit 0
HOOK
    chmod +x "$REMOTE/hooks/update"
    export FZF_STUB_STEP="feature/old;;feature/new"
    run gb_input 'y\n' stale --all
    [ "$status" -eq 1 ]
    [[ "$output" == *"Failed to delete origin/feature/old"* ]] || false
    [[ "$output" == *"Deleted origin/feature/new"* ]] || false
    remote_has_branch feature/old
    ! remote_has_branch feature/new
}
