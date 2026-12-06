#!/usr/bin/env bats

load helpers/setup

setup() {
    setup_repo
}

@test "create while on main starts from the latest origin/main" {
    remote_commit main main.txt "new" "main moved"
    run gb create PROJ-1 fresh start
    [ "$status" -eq 0 ]
    [ "$(git branch --show-current)" = "feature/PROJ-1-fresh-start" ]
    git merge-base --is-ancestor origin/main HEAD
    [ -f main.txt ]
    # Tracks its own remote branch, not origin/main
    [ "$(git rev-parse --abbrev-ref '@{upstream}')" = "origin/feature/PROJ-1-fresh-start" ]
}

@test "issue keys: plain, with digits, lowercase and Jira URLs" {
    run gb create --no-push AB2-45 one
    [ "$(git branch --show-current)" = "feature/AB2-45-one" ]
    git switch --quiet main
    run gb create --no-push proj-7 two
    [ "$(git branch --show-current)" = "feature/PROJ-7-two" ]
    git switch --quiet main
    run gb create --no-push "https://jira.example.com/browse/XY-9" three
    [ "$(git branch --show-current)" = "feature/XY-9-three" ]
}

@test "text without an issue key uses the fallback and keeps the words" {
    run gb create --no-push fix login bug
    [ "$(git branch --show-current)" = "feature/NOISSUE-fix-login-bug" ]
}

@test "accents and umlauts are transliterated" {
    run gb create --no-push PROJ-2 "Über Änderung für Café"
    [ "$status" -eq 0 ]
    [ "$(git branch --show-current)" = "feature/PROJ-2-ueber-aenderung-fuer-cafe" ]
}

@test "--hotfix and --no-push" {
    run gb create --hotfix --no-push PROJ-3 urgent
    [ "$(git branch --show-current)" = "hotfix/PROJ-3-urgent" ]
    ! remote_has_branch hotfix/PROJ-3-urgent
}

@test "GITBASH_CREATE_AUTO_PUSH=no disables the push" {
    echo 'GITBASH_CREATE_AUTO_PUSH="no"' > "$HOME/.gitbashrc"
    run gb create PROJ-4 local only
    [ "$status" -eq 0 ]
    ! remote_has_branch feature/PROJ-4-local-only
}

@test "a branch that already exists on the remote is refused" {
    remote_commit feature/PROJ-5-taken x.txt "x" "someone else"
    run gb create PROJ-5 taken
    [ "$status" -eq 1 ]
    [[ "$output" == *"already exists on 'origin'"* ]]
}

@test "an invalid prefix is reported instead of failing later" {
    echo 'GITBASH_CREATE_BRANCH_PREFIX="my team"' > "$HOME/.gitbashrc"
    run gb create --no-push PROJ-6 x
    [ "$status" -eq 1 ]
    [[ "$output" == *"not a valid branch name"* ]]
}

@test "interactive create asks for issue and title" {
    run gb_input 'PROJ-8\nasked title\n' create --no-push
    [ "$status" -eq 0 ]
    [ "$(git branch --show-current)" = "feature/PROJ-8-asked-title" ]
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

@test "create starts from the remote branch, not a tag named like it" {
    _tag_unreviewed origin/main
    run gb create --no-push PROJ-1 work
    [ "$status" -eq 0 ]
    [ "$(git rev-parse HEAD)" = "$(git rev-parse refs/remotes/origin/main)" ]
    [[ "$output" == *"(from origin/main)"* ]]
}

@test "create follows a renamed default branch" {
    git -C "$REMOTE" branch -m main trunk
    git -C "$REMOTE" symbolic-ref HEAD refs/heads/trunk
    remote_commit trunk trunk.txt "t" "trunk moved"
    git fetch --quiet --prune origin
    run gb create --no-push PROJ-1 after rename
    [ "$status" -eq 0 ]
    [ -f trunk.txt ]
    [ "$(git rev-parse HEAD)" = "$(git rev-parse refs/remotes/origin/trunk)" ]
}

@test "issue keys from other issue URLs" {
    run gb create --no-push "https://acme.atlassian.net/issues/PROJ-123?filter=1" one
    [ "$(git branch --show-current)" = "feature/PROJ-123-one" ]
    git switch --quiet main
    run gb create --no-push "https://linear.app/acme/issue/ENG-42/some-title" two
    [ "$(git branch --show-current)" = "feature/ENG-42-two" ]
}

@test "a link without an issue key is not put into the branch name" {
    run gb create --no-push "https://github.com/acme/repo/issues/12" fix login
    [ "$status" -eq 0 ]
    [ "$(git branch --show-current)" = "feature/NOISSUE-fix-login" ]
}

@test "--no-issue takes a first word like utf-8 as part of the title" {
    run gb create --no-push utf-8 encoding fix
    [ "$(git branch --show-current)" = "feature/UTF-8-encoding-fix" ]
    git switch --quiet main
    run gb create --no-push -n utf-8 encoding fix
    [ "$(git branch --show-current)" = "feature/NOISSUE-utf-8-encoding-fix" ]
}

@test "long titles are cut at a word" {
    run gb create --no-push PROJ-9 As a user I want to be able to reset my password from the login screen so that I can regain access
    [ "$status" -eq 0 ]
    [ "$(git branch --show-current)" = "feature/PROJ-9-as-a-user-i-want-to-be-able-to-reset-my-password-from-the" ]
}
