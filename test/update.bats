#!/usr/bin/env bats

load helpers/setup

setup() {
    setup_repo
    git switch --quiet -c feature/work
    commit_file work.txt "work" "my work"
    remote_commit main main.txt "new on main" "main moved"
}

@test "update merges the latest remote base branch" {
    run gb update
    [ "$status" -eq 0 ]
    git merge-base --is-ancestor origin/main HEAD
    [ -f main.txt ]
}

@test "update fast-forwards the local base branch too" {
    run gb update
    [ "$(git rev-parse main)" = "$(git rev-parse origin/main)" ]
}

@test "update with local changes can stash them and restores them afterwards" {
    echo "wip" >> work.txt
    run gb_input 's\n' update
    [ "$status" -eq 0 ]
    [ -f main.txt ]
    grep -q wip work.txt
    [ -z "$(git stash list)" ]
}

@test "update with local changes can commit them (commit is available in binary mode)" {
    echo "wip" >> work.txt
    run gb_input 'c\nwip commit\n' update
    [ "$status" -eq 0 ]
    git log --format=%s | grep -qx "wip commit"
    [ -z "$(git status --porcelain)" ]
    [ -f main.txt ]
}

@test "answering 'no' aborts the update" {
    echo "wip" >> work.txt
    run gb_input 'no\n' update
    [ "$status" -eq 1 ]
    [ ! -f main.txt ]
    grep -q wip work.txt
}

@test "update reports conflicts and returns an error" {
    commit_file main.txt "my conflicting content" "conflict"
    run gb update
    [ "$status" -eq 1 ]
    [[ "$output" == *"Merge conflicts in"* ]] || false
    [[ "$output" == *"main.txt"* ]] || false
    # The default merge tool (stubbed) is opened on the repository
    [ "$(cat "$MERGE_TOOL_LOG")" = "." ]
}

@test "update on the base branch fast-forwards it" {
    git switch --quiet main
    run gb update
    [ "$status" -eq 0 ]
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ]
}

@test "update -p pushes the merged branch" {
    run gb update -p
    [ "$status" -eq 0 ]
    [ "$(git ls-remote "$REMOTE" refs/heads/feature/work | cut -f1)" = "$(git rev-parse HEAD)" ]
}

# A commit that is not on main, tagged with the name git would also try for a
# branch (like a tag pushed by someone who can't push to main)
_tag_unreviewed() {
    local name="$1" commit
    git switch --quiet --detach
    commit_file unreviewed.txt "unreviewed" "unreviewed change"
    commit=$(git rev-parse HEAD)
    git switch --quiet -
    git tag "$name" "$commit"
}

@test "update merges the remote branch, not a tag named like it" {
    _tag_unreviewed origin/main
    run gb update
    [ "$status" -eq 0 ]
    [ ! -e unreviewed.txt ]
    [ -e main.txt ]
}

@test "update on the base branch pulls the branch, not a tag named like it" {
    git switch --quiet main
    _tag_unreviewed main
    git push --quiet origin refs/tags/main 2>/dev/null
    git reset --quiet --hard HEAD~0
    run gb update
    [ "$status" -eq 0 ]
    [ ! -e unreviewed.txt ]
    [ "$(git rev-parse HEAD)" = "$(git rev-parse refs/remotes/origin/main)" ]
}

@test "update -y stashes local changes instead of asking" {
    echo "wip" >> work.txt
    run gb update -y
    [ "$status" -eq 0 ]
    [[ "$output" != *"[c]ommit"* ]] || false
    [ -f main.txt ]
    grep -q wip work.txt
    [ -z "$(git stash list)" ]
}

@test "the merge commit names the branch like git does, not the full ref" {
    run gb update
    [ "$status" -eq 0 ]
    [ "$(git log -1 --format=%s)" = "Merge remote-tracking branch 'origin/main' into feature/work" ]
}

# The remote renames its default branch: main -> trunk
rename_default_branch() {
    git -C "$REMOTE" branch -m main trunk
    git -C "$REMOTE" symbolic-ref HEAD refs/heads/trunk
    remote_commit trunk trunk.txt "t" "trunk moved"
}

@test "update follows a renamed default branch" {
    rename_default_branch
    run gb update
    [ "$status" -eq 0 ]
    [[ "$output" == *"default branch of 'origin' is now 'trunk'"* ]] || false
    [ -f trunk.txt ]
    [ "$(git symbolic-ref refs/remotes/origin/HEAD)" = "refs/remotes/origin/trunk" ]
}

@test "update follows a renamed default branch after its old name was pruned" {
    rename_default_branch
    git fetch --quiet --prune origin
    run gb update
    [ "$status" -eq 0 ]
    [ -f trunk.txt ]
}

@test "update on the old default branch says where it went" {
    rename_default_branch
    git switch --quiet main
    run gb update
    [ "$status" -eq 1 ]
    [[ "$output" == *"default branch is now 'trunk'"* ]]
}

@test "a set GITBASH_BASE_BRANCH is not replaced by the remote's default branch" {
    rename_default_branch
    echo 'GITBASH_BASE_BRANCH="main"' > "$HOME/.gitbashrc"
    run gb update
    [ "$status" -eq 1 ]
    [[ "$output" == *"Could not fetch 'main'"* ]] || false
    [ ! -f trunk.txt ]
}
