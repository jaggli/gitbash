#!/usr/bin/env bats

load helpers/setup

setup() {
    setup_repo
}

# Category and pre-selection of a branch in the JSON output
json_field() {
    local branch="$1" field="$2"
    gb cleanup --json | tr '{' '\n' | grep "\"name\":\"$branch\"" | sed -E "s/.*\"$field\":(\"[^\"]*\"|[a-z0-9]+).*/\\1/"
}

@test "cleanup works with local branches that have no upstream" {
    git switch --quiet -c local-only
    commit_file l.txt "l" "local work"
    git switch --quiet main
    run gb cleanup --json
    [ "$status" -eq 0 ]
    [[ "$output" == *'"name":"local-only"'* ]]
}

@test "a branch tracking origin/main under another name is not treated as merged" {
    git switch --quiet -c wip origin/main
    commit_file w.txt "w" "unpushed work"
    git switch --quiet main
    [ "$(json_field wip category)" = '"recent"' ]
    [ "$(json_field wip preselected)" = "false" ]
    [ "$(json_field wip unpushed_commits)" = "1" ]
}

@test "merged branches whose remote is gone are pre-selected" {
    git switch --quiet -c feature/done
    commit_file d.txt "d" "done"
    git push --quiet -u origin feature/done 2>/dev/null
    git switch --quiet main
    git merge --quiet --no-edit feature/done
    git push --quiet origin main 2>/dev/null
    git push --quiet origin --delete feature/done 2>/dev/null
    [ "$(json_field feature/done category)" = '"merged"' ]
    [ "$(json_field feature/done preselected)" = "true" ]
}

@test "squash-merged branches are detected as merged" {
    git switch --quiet -c feature/squash
    commit_file s1.txt "1" "part 1"
    commit_file s2.txt "2" "part 2"
    git push --quiet -u origin feature/squash 2>/dev/null
    git switch --quiet main
    git merge --quiet --squash feature/squash
    git commit --quiet -m "squashed"
    git push --quiet origin main 2>/dev/null
    git push --quiet origin --delete feature/squash 2>/dev/null
    [ "$(json_field feature/squash category)" = '"merged"' ]
}

@test "a gone branch with unmerged work is labeled GONE and not pre-selected" {
    git switch --quiet -c feature/gone
    commit_file g.txt "g" "never merged"
    git push --quiet -u origin feature/gone 2>/dev/null
    git push --quiet origin --delete feature/gone 2>/dev/null
    git switch --quiet main
    [ "$(json_field feature/gone category)" = '"gone"' ]
    [ "$(json_field feature/gone preselected)" = "false" ]
}

@test "stale branches are pre-selected only when everything is pushed" {
    git switch --quiet -c old-pushed
    commit_file o.txt "o" "old" "2020-01-01T00:00:00"
    git push --quiet -u origin old-pushed 2>/dev/null
    git switch --quiet -c old-local main
    commit_file p.txt "p" "old local" "2020-01-01T00:00:00"
    git switch --quiet main
    [ "$(json_field old-pushed category)" = '"stale"' ]
    [ "$(json_field old-pushed preselected)" = "true" ]
    [ "$(json_field old-local category)" = '"stale"' ]
    [ "$(json_field old-local preselected)" = "false" ]
}

@test "protected branches are never listed" {
    git branch develop
    git branch release/1.0
    run gb cleanup --json
    [[ "$output" != *'"name":"develop"'* ]] || false
    [[ "$output" != *'"name":"release/1.0"'* ]] || false
    [[ "$output" != *'"name":"main"'* ]]
}

@test "--dry-run lists pre-selected branches without fzf and deletes nothing" {
    git switch --quiet -c old-pushed
    commit_file o.txt "o" "old" "2020-01-01T00:00:00"
    git push --quiet -u origin old-pushed 2>/dev/null
    git switch --quiet main
    run gb cleanup --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"Would delete 1 branch(es) or worktree(s)"* ]] || false
    git show-ref --verify --quiet refs/heads/old-pushed
    [ ! -e "$FZF_STUB_LOG" ]
}

@test "--yes deletes only pre-selected branches" {
    git switch --quiet -c old-pushed
    commit_file o.txt "o" "old" "2020-01-01T00:00:00"
    git push --quiet -u origin old-pushed 2>/dev/null
    git switch --quiet -c recent main
    commit_file r.txt "r" "recent"
    git switch --quiet main
    run gb cleanup --yes
    [ "$status" -eq 0 ]
    ! git show-ref --verify --quiet refs/heads/old-pushed
    git show-ref --verify --quiet refs/heads/recent
}

@test "interactive delete of unmerged work needs a second confirmation" {
    git switch --quiet -c wip origin/main
    commit_file w.txt "w" "unpushed work"
    git switch --quiet main
    export FZF_STUB_STEP="wip"
    # "y" to delete, then EOF on the force-delete question (default no)
    run gb_input 'y\n' cleanup
    [ "$status" -eq 0 ]
    [[ "$output" == *"not merged"* ]] || false
    git show-ref --verify --quiet refs/heads/wip

    # "y" twice force-deletes
    run gb_input 'y\ny\n' cleanup
    ! git show-ref --verify --quiet refs/heads/wip
}

@test "the picker gets pre-selection bindings and a clean fzf environment" {
    git switch --quiet -c old-pushed
    commit_file o.txt "o" "old" "2020-01-01T00:00:00"
    git push --quiet -u origin old-pushed 2>/dev/null
    git switch --quiet main
    export FZF_DEFAULT_OPTS="--print-query"
    run gb cleanup
    fzf_args | grep -qx "load:first+toggle+down+first"
    fzf_env | grep -qx "FZF_DEFAULT_OPTS="
    fzf_env | grep -q "^SHELL=.*bash$"
}

@test "shows the author, not the committer (GitHub 'Update branch' merges)" {
    git switch --quiet -c web-merged
    printf 'w\n' > w.txt
    git add w.txt
    GIT_AUTHOR_NAME="Jane Doe" GIT_AUTHOR_EMAIL="jane@example.com" \
        GIT_COMMITTER_NAME="GitHub" GIT_COMMITTER_EMAIL="noreply@github.com" \
        git commit --quiet -m "Merge branch 'main' into web-merged"
    git switch --quiet main
    [ "$(json_field web-merged author_name)" = '"Jane Doe"' ]
    [ "$(json_field web-merged author_email)" = '"jane@example.com"' ]
}

@test "-n is --dry-run and --days takes a separate value" {
    git switch --quiet -c old-merged
    git switch --quiet main
    run gb cleanup -n --days 1
    [ "$status" -eq 0 ]
    git show-ref --verify --quiet refs/heads/old-merged
}

@test "C1 control characters in branch names are not printed" {
    local name
    name="old$(printf '\302\233')2J"
    commit_file old.txt "old" "old work" "2020-01-01T00:00:00"
    git push --quiet origin main 2>/dev/null
    git branch "$name"
    run gb cleanup --dry-run
    [[ "$output" == *"  - old2J"* ]] || false
    [[ "$output" != *$'\302\233'* ]]
}

@test "a tag named like a branch doesn't hide or rename the branch" {
    git switch --quiet -c feature/done
    commit_file d.txt "d" "done" "2020-01-01T00:00:00"
    git switch --quiet main
    git merge --quiet --no-edit feature/done
    git push --quiet origin main 2>/dev/null
    git tag feature/done feature/done
    git tag main main
    run gb cleanup --json
    [[ "$output" == *'"name":"feature/done"'* ]] || false
    [[ "$output" != *'heads/'* ]] || false
    [[ "$output" != *'"name":"main"'* ]]
}


@test "a fetch that can't update one branch names it and updates the others" {
    remote_commit feature/locked l.txt "l" "locked"
    remote_commit feature/other o.txt "o" "other"
    mkdir -p .git/refs/remotes/origin/feature
    touch .git/refs/remotes/origin/feature/locked.lock
    git config core.ignoreCase false
    run gb cleanup --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"Fetch could not update origin/feature/locked; all other branches were updated."* ]] || false
    [[ "$output" == *"error: cannot lock ref 'refs/remotes/origin/feature/locked'"* ]] || false
    [[ "$output" != *"differ only in case"* ]] || false
    [ -n "$(git for-each-ref refs/remotes/origin/feature/other)" ]
}

@test "on a case-insensitive file system, a failed ref update explains branch names that differ only in case" {
    remote_commit feature/locked l.txt "l" "locked"
    mkdir -p .git/refs/remotes/origin/feature
    touch .git/refs/remotes/origin/feature/locked.lock
    git config core.ignoreCase true
    run gb cleanup --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"differ only in case"* ]] || false
}

@test "a failed fetch shows git's error" {
    git remote set-url origin "$BATS_TEST_TMPDIR/missing.git"
    run gb cleanup --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"Fetch failed; continuing with local data."* ]] || false
    [[ "$output" == *"missing.git"* ]] || false
}

@test "a failed fetch prints nothing in JSON mode" {
    git remote set-url origin "$BATS_TEST_TMPDIR/missing.git"
    run gb cleanup --json
    [ "$status" -eq 0 ]
    [ "$output" = "[]" ]
}

@test "a branch name with '|' in it doesn't get another branch deleted" {
    # Not on Windows: '|' can't be in a file name there, so not in a branch name
    gb_is_windows_host && skip "no '|' in branch names on Windows"
    git switch --quiet -c 'foo|bar'
    commit_file f.txt "f" "old and merged" "2020-01-01T00:00:00"
    git switch --quiet main
    git merge --quiet --no-edit 'foo|bar'
    git push --quiet origin main 2>/dev/null
    git switch --quiet -c foo
    commit_file w.txt "w" "unpushed work"
    git switch --quiet main

    [ "$(json_field 'foo|bar' category)" = '"merged"' ]
    [ "$(json_field foo unpushed_commits)" = "1" ]
    run gb cleanup --yes
    [ "$status" -eq 0 ]
    ! git show-ref --verify --quiet 'refs/heads/foo|bar'
    git show-ref --verify --quiet refs/heads/foo
}

# A merged branch, gone on the remote, in the worktree $WT
merged_worktree() {
    WT="$BATS_TEST_TMPDIR/wt"
    git switch --quiet -c feature/wt
    commit_file wt.txt "w" "worktree work"
    git push --quiet -u origin feature/wt 2>/dev/null
    git switch --quiet main
    git merge --quiet --no-edit feature/wt
    git push --quiet origin main 2>/dev/null
    git push --quiet origin --delete feature/wt 2>/dev/null
    git worktree add --quiet "$WT" feature/wt
}

@test "a merged branch in a clean worktree is deleted together with the worktree" {
    merged_worktree
    [ "$(json_field feature/wt preselected)" = "true" ]
    run gb cleanup --yes
    [ "$status" -eq 0 ]
    [ ! -e "$WT" ]
    ! git show-ref --verify --quiet refs/heads/feature/wt
}

@test "a worktree with untracked files is not pre-selected, and needs a second confirmation" {
    merged_worktree
    echo precious > "$WT/untracked.txt"
    # Also when the user's config hides untracked files
    git config --global status.showUntrackedFiles no
    [ "$(json_field feature/wt preselected)" = "false" ]
    export FZF_STUB_STEP="feature/wt"
    run gb_input 'y\n' cleanup
    [ "$status" -eq 0 ]
    fzf_input | grep -q "(worktree: has changes)"
    [[ "$output" == *"?? untracked.txt"* ]] || false
    [ -e "$WT/untracked.txt" ]
    git show-ref --verify --quiet refs/heads/feature/wt

    # "y" twice force-removes it
    run gb_input 'y\ny\n' cleanup
    [ "$status" -eq 0 ]
    [ ! -e "$WT" ]
    ! git show-ref --verify --quiet refs/heads/feature/wt
}

@test "a locked worktree is never removed" {
    merged_worktree
    git worktree lock "$WT"
    run gb cleanup --yes
    [ "$status" -eq 0 ]
    [ -e "$WT/wt.txt" ]
    git show-ref --verify --quiet refs/heads/feature/wt
}

@test "a worktree that contains another worktree is never removed" {
    merged_worktree
    echo nested >> .git/info/exclude
    git worktree add --quiet -b inner "$WT/nested"
    echo precious > "$WT/nested/untracked.txt"
    [ "$(json_field feature/wt preselected)" = "false" ]
    export FZF_STUB_STEP="feature/wt"
    run gb_input 'y\n' cleanup
    [[ "$output" == *"Skipped feature/wt"*"contains another worktree"* ]] || false
    [ -e "$WT/nested/untracked.txt" ]
}

@test "from a linked worktree, a branch in the main worktree is skipped" {
    merged_worktree
    git switch --quiet -c in-main
    cd "$WT"
    export FZF_STUB_STEP="in-main"
    run gb_input 'y\n' cleanup
    [[ "$output" == *"Skipped in-main"*"main worktree"* ]] || false
    git show-ref --verify --quiet refs/heads/in-main
}

@test "a new worktree on an old commit is not pre-selected" {
    commit_file o.txt "o" "old" "2020-01-01T00:00:00"
    git push --quiet origin main 2>/dev/null
    git worktree add --quiet -b fresh "$BATS_TEST_TMPDIR/fresh"
    git worktree add --quiet --detach "$BATS_TEST_TMPDIR/detached"
    [ "$(json_field fresh category)" = '"merged"' ]
    run gb cleanup --yes
    [ "$status" -eq 0 ]
    [ -d "$BATS_TEST_TMPDIR/fresh" ]
    [ -d "$BATS_TEST_TMPDIR/detached" ]
}

@test "an unused worktree without a branch is removed" {
    GIT_COMMITTER_DATE="2020-01-01T00:00:00" git worktree add --quiet --detach "$BATS_TEST_TMPDIR/detached"
    run gb cleanup --json
    [[ "$output" == *'"name":null'*'"preselected":true'*'/detached"'* ]] || false
    run gb cleanup --yes
    [ "$status" -eq 0 ]
    [ ! -e "$BATS_TEST_TMPDIR/detached" ]
}

@test "removing a worktree with commits that are on no branch needs a second confirmation" {
    local wt="$BATS_TEST_TMPDIR/detached"
    git worktree add --quiet --detach "$wt"
    (cd "$wt" && commit_file d.txt "d" "only here")
    export FZF_STUB_STEP="detached"
    run gb_input 'y\n' cleanup
    [[ "$output" == *"only here"* ]] || false
    [ -d "$wt" ]
    run gb_input 'y\ny\n' cleanup
    [ ! -e "$wt" ]
}

@test "a worktree whose folder is missing is cleaned up, unless it has unpushed commits" {
    git worktree add --quiet --detach "$BATS_TEST_TMPDIR/a"
    git worktree add --quiet --detach "$BATS_TEST_TMPDIR/b"
    (cd "$BATS_TEST_TMPDIR/b" && commit_file b.txt "b" "only here")
    rm -rf "$BATS_TEST_TMPDIR/a" "$BATS_TEST_TMPDIR/b"
    run gb cleanup --yes
    [ "$status" -eq 0 ]
    run git worktree list
    [[ "$output" != *"/a "* ]] || false
    [[ "$output" == *"/b "* ]]
}

# feature/pr is gone on the remote and not merged as far as git can tell
pr_branch() {
    git config --global url."$REMOTE".insteadOf "https://github.com/acme/repo.git"
    git remote set-url origin "https://github.com/acme/repo.git"
    git switch --quiet -c feature/pr
    commit_file p.txt "p" "work"
    git push --quiet -u origin feature/pr 2>/dev/null
    git push --quiet origin --delete feature/pr 2>/dev/null
    git switch --quiet main
}

@test "a branch whose commit is in a pull request merged into the base is merged" {
    pr_branch
    export GH_STUB_GRAPHQL="$(git rev-parse feature/pr) main"
    [ "$(json_field feature/pr category)" = '"merged"' ]
    [ "$(json_field feature/pr preselected)" = "true" ]
    [ "$(json_field feature/pr unpushed_commits)" = "0" ]
    run gb cleanup --yes
    ! git show-ref --verify --quiet refs/heads/feature/pr
}

@test "a pull request merged into another branch, or without the local commits, doesn't count" {
    pr_branch
    export GH_STUB_GRAPHQL="$(git rev-parse feature/pr) develop"
    [ "$(json_field feature/pr category)" = '"gone"' ]
    export GH_STUB_GRAPHQL="$(git rev-parse feature/pr) main"
    git switch --quiet feature/pr
    commit_file q.txt "q" "after the merge"
    git switch --quiet main
    [ "$(json_field feature/pr category)" = '"gone"' ]
    [ "$(json_field feature/pr preselected)" = "false" ]
}

@test "unpushed commits are counted for branches ahead of their remote branch" {
    git switch --quiet -c feature/ahead
    commit_file a.txt "a" "pushed"
    git push --quiet -u origin feature/ahead 2>/dev/null
    git switch --quiet main
    [ "$(json_field feature/ahead unpushed_commits)" = "0" ]
    git switch --quiet feature/ahead
    commit_file b.txt "b" "not pushed"
    commit_file c.txt "c" "not pushed either"
    git switch --quiet main
    [ "$(json_field feature/ahead unpushed_commits)" = "2" ]
}
