#!/usr/bin/env bats

load helpers/setup

setup() {
    setup_repo
    # The remote looks like GitHub but actually points to the local bare repo
    git config --global url."$REMOTE".insteadOf "https://github.com/acme/repo.git"
    git remote set-url origin "https://github.com/acme/repo.git"
}

web_base() {
    bash -c 'source "$1"; gb_web_url "$2"' _ "$PROJECT_DIR/commands/_utils.sh" "$1"
}

create_url() {
    bash -c 'source "$1"; _pr_create_url "$2" "$3" "${4:-}"' _ "$PROJECT_DIR/commands/pr.sh" "$1" "$2" "${3:-}"
}

@test "remote URLs are converted to web URLs without credentials" {
    [ "$(web_base git@github.com:acme/repo.git)" = "https://github.com/acme/repo" ]
    [ "$(web_base https://github.com/acme/repo.git)" = "https://github.com/acme/repo" ]
    [ "$(web_base https://user:ghp_secret@github.com/acme/repo.git)" = "https://github.com/acme/repo" ]
    [ "$(web_base ssh://git@github.example.com:2222/acme/repo.git)" = "https://github.example.com/acme/repo" ]
    [ "$(web_base git@gitlab.com:group/sub/repo.git)" = "https://gitlab.com/group/sub/repo" ]
    [ "$(web_base git@ssh.dev.azure.com:v3/org/proj/repo)" = "https://dev.azure.com/org/proj/_git/repo" ]
    run web_base /some/local/path
    [ "$status" -eq 1 ]
}

@test "pull request URLs match the hosting service and encode the branch" {
    [ "$(create_url https://github.com/acme/repo 'feature/a#b')" = "https://github.com/acme/repo/compare/feature/a%23b?expand=1" ]
    [ "$(create_url https://github.com/acme/repo 'feature/über')" = "https://github.com/acme/repo/compare/feature/%C3%BCber?expand=1" ]
    [ "$(create_url https://gitlab.com/g/r feature/x)" = "https://gitlab.com/g/r/-/merge_requests/new?merge_request%5Bsource_branch%5D=feature/x" ]
    [ "$(create_url https://bitbucket.org/t/r feature/x)" = "https://bitbucket.org/t/r/pull-requests/new?source=feature/x" ]
    [ "$(create_url https://dev.azure.com/o/p/_git/r feature/x)" = "https://dev.azure.com/o/p/_git/r/pullrequestcreate?sourceRef=feature/x" ]
}

@test "the hosting service is detected from the host name, not the repository name" {
    [ "$(create_url https://github.com/acme/gitlab-runner-config feature/x)" = "https://github.com/acme/gitlab-runner-config/compare/feature/x?expand=1" ]
    [ "$(create_url https://github.com/acme/bitbucket.org-mirror feature/x)" = "https://github.com/acme/bitbucket.org-mirror/compare/feature/x?expand=1" ]
    [ "$(create_url https://GitLab.Company.com/g/r feature/x)" = "https://GitLab.Company.com/g/r/-/merge_requests/new?merge_request%5Bsource_branch%5D=feature/x" ]
}

@test "GITBASH_HOSTING sets the hosting service of a self-hosted GitLab" {
    [ "$(GITBASH_HOSTING=gitlab create_url https://git.company.com/g/r feature/x)" = "https://git.company.com/g/r/-/merge_requests/new?merge_request%5Bsource_branch%5D=feature/x" ]

    echo 'GITBASH_HOSTING="gitlab"' > .gitbashrc
    git switch --quiet -c feature/hosted
    git push --quiet -u origin feature/hosted 2>/dev/null
    run gb pr --print
    [ "$status" -eq 0 ]
    [[ "$output" == *"https://github.com/acme/repo/-/merge_requests/new?merge_request%5Bsource_branch%5D=feature/hosted"* ]]
}

@test "pull requests target a configured base branch" {
    [ "$(create_url https://github.com/acme/repo feature/x develop)" = "https://github.com/acme/repo/compare/develop...feature/x?expand=1" ]
    [ "$(create_url https://gitlab.com/g/r feature/x release/1.0)" = "https://gitlab.com/g/r/-/merge_requests/new?merge_request%5Bsource_branch%5D=feature/x&merge_request%5Btarget_branch%5D=release/1.0" ]
    [ "$(create_url https://bitbucket.org/t/r feature/x develop)" = "https://bitbucket.org/t/r/pull-requests/new?source=feature/x&dest=develop" ]
    [ "$(create_url https://dev.azure.com/o/p/_git/r feature/x develop)" = "https://dev.azure.com/o/p/_git/r/pullrequestcreate?sourceRef=feature/x&targetRef=develop" ]

    git switch --quiet -c feature/target
    git push --quiet -u origin feature/target 2>/dev/null
    echo 'GITBASH_BASE_BRANCH="develop"' > .gitbashrc-user
    run gb pr --print
    [[ "$output" == *"https://github.com/acme/repo/compare/develop...feature/target?expand=1"* ]]
}

@test "pr -p on an unpushed branch pushes it and opens the compare page" {
    git switch --quiet -c feature/pr
    commit_file f.txt "x" "work"
    run gb pr -p
    [ "$status" -eq 0 ]
    remote_has_branch feature/pr
    [ "$(cat "$OPEN_LOG")" = "https://github.com/acme/repo/compare/feature/pr?expand=1" ]
}

@test "pr offers to push a branch that is not on the remote (default yes)" {
    git switch --quiet -c feature/offer
    commit_file f.txt "x" "work"
    run gb pr
    [ "$status" -eq 0 ]
    remote_has_branch feature/offer
}

@test "pr --print prints the URL instead of opening it" {
    git switch --quiet -c feature/print
    git push --quiet -u origin feature/print 2>/dev/null
    run gb pr --print
    [ "$status" -eq 0 ]
    [[ "$output" == *"https://github.com/acme/repo/compare/feature/print?expand=1"* ]] || false
    [ ! -e "$OPEN_LOG" ]
}

@test "pr -y passes --yes on to the commit it runs" {
    git switch --quiet -c feature/yes
    echo "new" > new-file.txt
    run gb_input 'wip\n' pr -y
    [ "$status" -eq 0 ]
    [[ "$output" != *"Add these files"* ]] || false
    [ -z "$(git status --porcelain)" ]
}

@test "pr --print asks nothing and changes nothing" {
    git switch --quiet -c feature/quiet
    commit_file f.txt "x" "work"
    echo "new" > untracked.txt
    run gb pr --print
    [ "$status" -eq 0 ]
    [ "$output" = "https://github.com/acme/repo/compare/feature/quiet?expand=1" ]
    [ -n "$(git status --porcelain)" ]
    ! remote_has_branch feature/quiet
}

@test "pr on a merged branch opens the merged PR instead of pushing" {
    git switch --quiet -c feature/merged
    commit_file f.txt "x" "work"
    export GH_STUB_PR_JSON="MERGED $(git rev-parse HEAD) https://github.com/acme/repo/pull/7"
    run gb pr
    [ "$status" -eq 0 ]
    run remote_has_branch feature/merged
    [ "$status" -ne 0 ]
    [ "$(cat "$OPEN_LOG")" = "https://github.com/acme/repo/pull/7" ]
}

@test "pr on a merged branch with new commits offers to push them" {
    git switch --quiet -c feature/merged-more
    commit_file f.txt "x" "work"
    export GH_STUB_PR_JSON="MERGED $(git rev-parse HEAD) https://github.com/acme/repo/pull/7"
    commit_file g.txt "y" "more work"
    run gb pr
    [ "$status" -eq 0 ]
    remote_has_branch feature/merged-more
}
