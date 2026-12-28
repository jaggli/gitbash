# gitbash

## 3.4.0

### Minor Changes

- a28b6a9: `cleanup` finds more merged branches and cleans up worktrees. With `gh` installed, branches whose pull request was merged on GitHub count as merged, also when the squash merge has commits the local branch doesn't have ("Update branch"). A merged branch in another worktree is deleted together with the worktree, and worktrees without a branch or with a missing folder are listed too. Removing a worktree with changes or untracked files needs a second confirmation; locked ones and ones that contain another worktree are never removed. `--yes` removes pre-selected worktrees as well. `--json` has a new `worktree` field; `name` is `null` for a worktree without a branch.

## 3.3.0

### Minor Changes

- 8d0a4f0: `create` reads the issue key from more links (Jira `/issues/KEY`, and the first `KEY-123` in the URL of other trackers such as Linear); a link without a key no longer ends up in the branch name. Titles longer than 60 characters are cut at a word. New `-n|--no-issue` takes all words as the title, for a first word like `utf-8` that looks like an issue key.
- 8d0a4f0: Settings in the environment win over the config files, so `GITBASH_BASE_BRANCH=develop update` works for a single run. Before, any config file that set the key (also to an empty value, as `gitbash --config` writes) silently won. Empty variables are ignored, and branches protected by a repository's `.gitbashrc` stay protected.
- 8d0a4f0: `pr` detects the hosting service from the remote's host name instead of the whole URL: a GitHub repository named `gitlab-runner-config` no longer gets a GitLab link. New setting `GITBASH_HOSTING` (`auto`, `github`, `gitlab`, `bitbucket`, `azure`) for a self-hosted GitLab on a name without "gitlab" in it. With `GITBASH_BASE_BRANCH` set, the create page targets that branch instead of the repository's default.
- 00ec523: `switch` lists the most recently committed branches first (the current branch last) instead of alphabetically, and `switch -` goes back to the previous branch. Building the list no longer starts a process per branch: with 2,000 remote branches it took 4.6 s and now takes a fraction of that. A search word that matches known branches switches or opens the picker without contacting the remote first; the remote is only asked when nothing matches or the filter is a whole branch name with a `/`. `Del` on a branch checked out in another worktree shows git's reason instead of offering a force-delete that fails too.

### Patch Changes

- 8d0a4f0: `cleanup` knows about worktrees: a branch checked out in another worktree is marked "in worktree", never pre-selected, and skipped with the reason instead of being reported as "not merged". When git refuses to delete a branch, its message is shown. Classifying branches is about three times faster in repositories with many local branches.
- 8d0a4f0: `cleanup` no longer deletes the wrong branch when a branch name contains `|`: with a merged `foo|bar` and an unmerged `foo`, it force-deleted `foo`. `--json` is valid for such names too.
- 8d0a4f0: `pr --print` only prints the URL: it no longer asks to commit or push (and no longer fails in scripts when an untracked file exists). Combine it with `-p` to push first.
- 8d0a4f0: A default branch renamed on the remote (`main` → `trunk`) no longer breaks `update` and `create`: they ask the remote for the new default branch instead of failing with "couldn't find remote ref" or branching from the outdated local `main`. `cleanup`, `stale` and `reset-repo` repair the stored `origin/HEAD` when they fetch.
- 8d0a4f0: `repo` opens the URL directly instead of going through `gh repo view --web`, which opened the same page after an extra network request.
- 8d0a4f0: Small fixes: `status` no longer acts on the wrong path for a file with a tab in its name (it is listed and skipped); `commits 50 --help` shows the help; `gitbash --config-local` numbers its questions without gaps; `gitbash --update` names the npm registry, not GitHub, when it can't check for updates.
- 1c34462: The npm package no longer ships the `docs/` folder (a screenshot and contributor docs that nothing reads at runtime): the download shrinks from 165 KB to 55 KB.
- 8d0a4f0: `stale --json` applies `--my` and the filter words (before, they were ignored), and builds its list about three times faster on remotes with thousands of branches. Deleting several branches uses one push instead of one per branch, and reports the remote's reason for each branch it refused.
- 8d0a4f0: `update -y` stashes local changes for the update instead of asking what to do with them. The merge commit is named like git's own ("Merge remote-tracking branch 'origin/main' into feature/x") instead of showing the full ref name.

## 3.2.0

### Minor Changes

- 4a06e86: `status`: `Ctrl-X` adds the selected untracked files to `.gitignore` and refreshes the list.

### Patch Changes

- 47d6417: `pr` on a branch whose pull request was already merged now opens that pull request instead of offering to push the branch again (needs the GitHub CLI). New commits after the merge still go through the usual push and create flow.

## 3.1.2

### Patch Changes

- e672d13: `reset-repo`, `cleanup` and `stale` no longer fail to fetch when two deleted branches have names that differ only in case (`feature/Raven/x` and `feature/raven/x`). On macOS and Windows git can't prune both at once and reported a lock error; gitbash now deletes them one by one.

## 3.1.1

### Patch Changes

- 7553ba1: `cleanup` and `stale` now say why a fetch failed instead of only "Fetch failed" (#83). git fails the whole fetch when a single branch can't be updated: on macOS and Windows that happens on every fetch when the remote has branches whose names differ only in case (`Feature/x` and `feature/x`). The warning now names the branches that weren't updated, says that all others were, and explains the case conflict; other errors (network, access) show git's message.
- 5638536: `switch <branch>` now also finds a branch that was pushed to the remote since the last fetch: a branch name that is not known locally is fetched from the remote first, and a local tracking branch is created (#82).

## 3.1.0

### Minor Changes

- 026b188: Security: for installs made with `install.sh`, `gitbash --update` downloaded the install script from the newest GitHub release's git tag and ran it, so anyone able to create a release (for example with a leaked GitHub token) could run code on updating machines without npm's 2FA approval. The npm package now includes `install.sh`, the install script keeps its verified copy, and `--update` runs that copy (it still downloads the new version from npm and checks its sha512). Installations made before this version show a one-time command to update; npm and pnpm installs are not affected.

### Patch Changes

- 8867b34: Security: a repository that commits a `.gitbashrc-user` file could set `GITBASH_MERGE_COMMAND`, and `update` ran that program when a merge had conflicts. A `.gitbashrc-user` that is tracked by git is now treated like the committed `.gitbashrc`: it cannot choose a program to run.
- aae3c32: A repository's `.gitbashrc` (or committed `.gitbashrc-user`) that is a symbolic link is now ignored with a warning, instead of reading, and printing lines of, whatever file it points to.
- cc7a7ad: Security: gitbash passed short names like `origin/main` to git, which resolves them to a **tag** of the same name first. Anyone who can push a tag (for example to a repository where `main` is protected) could make `update` merge an unreviewed commit, `create` start new branches from it, and `reset-repo` reset your branch to it; a tag named like a branch also broke the base branch detection and the branch lists. gitbash now uses full ref names (`refs/remotes/origin/main`, `refs/heads/…`) everywhere.
- 28e67f4: The install script now only accepts plain version numbers like `3.1.0` (from `GITBASH_VERSION` or npm), not anything that merely starts like one.
- f63494a: `-y` (`GITBASH_ASSUME_YES`) and gitbash's internal `GITBASH_NESTED` and `GB_COLOR` are no longer exported to git hooks, editors and merge tools; only gitbash commands run by gitbash (and fzf previews) get them. Before, a gitbash started from a hook during `commit -y` answered yes to every question.
- 5badc09: A repository's committed `.gitbashrc` can now only add to `GITBASH_PROTECTED_BRANCHES`: branches protected by your own settings or the default (`main master develop release/*`) stay protected.
- a75719e: `pr` and `repo` no longer print the user name and password or token of a remote URL they can't open in a browser.
- 0bde366: Security: a repository's committed `.gitbashrc` can no longer turn off gitbash's update checks (`GITBASH_NO_UPDATE_CHECKS`), so users working in it still hear about security releases. Set it in `~/.gitbashrc` or an uncommitted `.gitbashrc-user` instead.
- 0e73723: Security: `reset-repo` ran `git submodule update --init`, which cloned every URL in the repository's `.gitmodules`, also submodules you never initialized (a fresh clone doesn't). It now only resets submodules that are already initialized; run `git submodule update --init` yourself to clone the others.
- 72985e2: Security: commit messages, file names, branch names and lines of a repository's `.gitbashrc` were printed with their terminal control characters, so a repository could write to the clipboard (OSC 52) or change what is shown before a confirmation. gitbash now removes control characters from them.
- 76acdcd: `gitbash --update` and the update check now take the latest version from npm, like the install script, instead of from GitHub releases. npm's `latest` tag only moves when a maintainer approves a release with 2FA.

## 3.0.1

### Patch Changes

- 2fba96a: `gitbash --config` on Windows no longer changes the PowerShell execution policy when you just press Enter: allowing local scripts now needs an explicit "y".
- 131ceaf: The install script (and `gitbash --update` for script installs) now installs the package published on npm and verifies it against npm's sha512 checksum before installing anything, instead of downloading GitHub's tag archive unverified.

## 3.0.0

### Major Changes

- a37876e: **Breaking:** `stash`, `status`, `branch`, `stashes`, `unstash`, `cleanstash` and `switch` reject unknown options and extra arguments instead of treating them as names or ignoring them (`stash -- -name` for a stash name starting with `-`).

  Consistent flags: `-y/--yes` is passed on to nested commands (`pr -y` no longer asks inside `commit`), and is now available on `create`, `commits`, `unstash` and `cleanstash`. New short forms `create -p` and `cleanup -n`; `--days` and `--age` also take a separate value.

- 5e1a51a: **Breaking:** pushing (`commit -p`, `pr -p`, `update -p`, `status`) now goes to the branch's upstream, e.g. a fork remote or a remote branch with a different name, instead of always to `origin/<branch>`. A branch started from `origin/main` is still pushed under its own name, never to `main`.

### Patch Changes

- 5c0426b: Help for `branch` and `stashes` no longer shows outdated example sessions or claims j/k navigation; README and CONTRIBUTING describe the dependencies and `create -t` correctly.
- eeb19f7: gitbash no longer exports `VERSION`, `SCRIPT_DIR` and `GITBASH_BIN` into the environment of git hooks, editors and merge tools.
- dc83098: Security: a committed `.gitbashrc` could set `GITBASH_BASE_BRANCH` to a git option such as `--output=<file>` and make `switch` or `cleanup` overwrite that file. Base branch names (from any config file or the remote's HEAD) and `GITBASH_REMOTE` can no longer start with `-`, and `stale` deletes remote branches through an explicit refspec.

## 2.2.2

### Patch Changes

- ae7f181: Windows: `gitbash --config` offers to load the gitbash functions in your PowerShell profiles (Windows PowerShell and PowerShell 7), creating the profile if needed, and to allow local scripts when PowerShell blocks them

## 2.2.1

### Patch Changes

- e678a23: Windows: `gitbash` now works in PowerShell and cmd after `npm i -g gitbash` (it ran WSL's bash instead of Git's). The PowerShell integration is one line in your `$PROFILE`: `gitbash --init --shell=pwsh | Out-String | Invoke-Expression`

## 2.2.0

### Minor Changes

- e69dc86: Windows support: gitbash runs in Git Bash and WSL (npm and the install script), opens pull requests and repositories in the Windows browser, offers to install fzf, delta and bat with winget, and `gitbash --init --shell=pwsh` prints functions to use the commands from PowerShell

## 2.1.0

### Minor Changes

- d572f6b: Show a colorful gitbash banner with the current version in `gitbash --help` (and `gitbash` without arguments), and color the section headings in the help of `gitbash` and all commands
- 9fbb349: `commits` only lists the current branch's own commits (not in the base branch; first-parent history on the base branch itself), `--all` shows all recent commits. It offers to fast-forward first when the upstream has new commits.
- 20040b8: Support `NO_COLOR` (https://no-color.org): a non-empty value now also turns off the colors of git output, `bat` and `delta` in previews, not only gitbash's own messages
- f0a86ce: New `repo` command: opens the repository's web page in the browser (via `gh repo view --web` when the GitHub CLI is available), `--print` prints the URL
- 7c7be1c: New `reset-repo` command: resets the current branch like a fresh clone (fetch, `reset --hard <remote>/<branch>`, delete untracked and ignored files) after listing what is lost and asking. Files matching the new `GITBASH_RESET_KEEP` setting (e.g. `.env`) and `.gitbashrc-user` are kept; `--dry-run` only lists, `--yes` skips the question
- af39075: Add `gitbash --update`, which installs the latest release with npm or the install script, depending on how gitbash was installed. gitbash now also checks for new releases in the background (at most once a day) and offers the update on the next command at a terminal (at most every other day), with an option to skip a version. Turn the checks off with `GITBASH_NO_UPDATE_CHECKS` or in `gitbash --config` / `--config-user`; they are always off in CI

### Patch Changes

- 98b9e01: `switch <name>` now switches directly when `<name>` is an exact branch name (e.g. `switch master`), even if other branches contain it too, instead of opening fzf
- 20aec1b: `unstash` now lists the restored files in green instead of git's red

## 2.0.1

### Patch Changes

- ff7f2b9: stale/cleanup: show the commit author instead of the committer, so branches updated via GitHub's "Update branch" button no longer show "GitHub" as the owner

## 2.0.0

### Major Changes

- 30949c3: gitbash 2.0: security, safety and reliability release.

  **Upgrading from 1.x**

  - **Restart your shell** after upgrading, so `eval "$(gitbash --init)"` picks up the new wrapper functions.
  - Config files are **read, not executed**: only plain `GITBASH_*="value"` lines are used, other lines are ignored with a warning. `GITBASH_MERGE_COMMAND` is ignored in a committed `.gitbashrc`.
  - `status` no longer commits and pushes after staging. Use `Ctrl-O` to commit.
  - `stale` toggles all/stale branches with `Ctrl-T` (was `Ctrl-A`).
  - Protected branches (base branch and `GITBASH_PROTECTED_BRANCHES`) are never offered for deletion. `cleanup` and `switch` delete with `git branch -d` and ask again before force-deleting unmerged work.
  - When your branch and the remote diverged, `commit -p`, `pr -p` and `update -p` ask whether to rebase, merge or abort instead of rebasing silently.
  - fzf 0.36 or newer is required for the interactive menus.

  **Security**

  - Config files (`~/.gitbashrc`, `.gitbashrc`, `.gitbashrc-user`) are now parsed instead of executed. Before, a cloned repository could run arbitrary code through its `.gitbashrc`.
  - A committed `.gitbashrc` can no longer choose the merge tool that `update` runs.
  - `pr` no longer passes credentials from an `https://user:token@` remote to the browser.

  **Fixes**

  - `commit -p`, `pr -p` and `update -p` no longer exit silently on branches that are not on the remote yet; new branches are pushed with tracking.
  - `cleanup` no longer exits silently when a local branch has no upstream.
  - `update` works with local changes again (the commit step failed when not using shell integration) and can stash them instead.
  - `cleanup` no longer labels unrelated branches (e.g. a branch tracking `origin/main` under another name) as merged, and never force-deletes unmerged work without a second confirmation.
  - `create` run on `main` now branches from the latest `origin/main` instead of a stale local `main`.
  - `status` handles file names with spaces, renames and partially staged files.
  - `commits` reverts selected commits newest first and supports merge commits.
  - `--amend -p` asks before force-pushing instead of rebasing onto the old commit.
  - User `FZF_DEFAULT_OPTS` and non-bash login shells no longer break menus and previews.
  - The release script now tags the release commit (tags pointed to the commit before).

  **Breaking changes**

  - Config files: only plain `GITBASH_*="value"` lines are read; anything else is ignored with a warning.
  - `gitbash --init` prints wrapper functions instead of sourcing the scripts. Restart your shell after upgrading. `--init --prefix=gb-` creates prefixed commands.
  - `status` no longer commits and pushes after staging; use `Ctrl-O` to commit.
  - `stale` toggles all/stale branches with `Ctrl-T` (was `Ctrl-A`). Its JSON `author_name` is now the last committer.
  - Protected branches (base branch and `GITBASH_PROTECTED_BRANCHES`, default `main master develop release/*`) are never listed by `stale`, `cleanup` or deletable in `switch`.
  - `cleanup` and `switch` delete with `git branch -d`; branch deletion in `switch` defaults to no.
  - Pushing after the remote diverged asks to rebase, merge or abort instead of rebasing silently.
  - Requires fzf 0.36+ for interactive menus and git 2.23+.

  **New**

  - Settings `GITBASH_PROTECTED_BRANCHES`, `GITBASH_BASE_BRANCH`, `GITBASH_REMOTE`, `GITBASH_CREATE_AUTO_PUSH`.
  - `commit --yes`, `commit --force-with-lease`, `commit -- <message>`; `cleanup --yes` and a non-interactive `--dry-run`; `create --push/--no-push`; `pr --print`.
  - `pr` opens existing pull requests via the GitHub CLI and supports GitLab, Bitbucket, Azure DevOps and GitHub Enterprise.
  - `cleanup` detects squash-merged branches and shows unpushed commits; new `[GONE]` label.
  - `create` transliterates umlauts and accents and accepts more issue key formats.
  - Colors respect `NO_COLOR`; errors go to stderr.
  - Test suite (bats) and CI on Ubuntu and macOS.

## 1.9.1

### Patch Changes

- dc7dfd5: confirm branch deletions
- 66ed630: Switch backspace does not delete branch

## 1.9.0

### Minor Changes

- fc22578: Add delete option to switch

### Patch Changes

- 57ad8b9: Improve zero match in switch, fixes #51
- fef572f: only allow delete local branches fixes #45
- baffd8b: Don't confirm, the commit if there are changes, AND the -p was provided. So -p assumes commiting

## 1.8.2

### Patch Changes

- 82a8b7f: Fix a bug in `switch` for direct selection

## 1.8.1

### Patch Changes

- ce7bc07: fix double listing in stale

## 1.8.0

### Minor Changes

- 85ab3fe: Add local user settings override

## 1.7.0

### Minor Changes

- 2bf4222: Add local config overrides, fixes #33

### Patch Changes

- 55eebb4: Don't ask for push, if there was nothing commited in pr

## 1.6.7

### Patch Changes

- d74d704: improve wording in readme

## 1.6.6

### Patch Changes

- ff0a179: remove links from readme, to hopefully display readme in npm again

## 1.6.5

### Patch Changes

- b9d90e8: refactor docs

## 1.6.4

### Patch Changes

- 8001953: Add comparison table in documentation

## 1.6.3

### Patch Changes

- chore: cleanup repository

## 1.6.2

### Patch Changes

- 68aacec: Improve cleanup performance
- f778d26: fix internal tool calling

## 1.6.1

### Patch Changes

- 7b6b022: fix version output
- 9475dfd: fix script import dir

## 1.6.0

### Minor Changes

- 1f8edda: Add a full changelog of what happened in the past

### Patch Changes

- 1a2b4da: Fix bug when there was still an old file present to display everything twice, fixes #20
- e014088: chore: Better and easier one-line release command in package.json
- f094076: Fix bug in switch for no-match filtes #18
- e4f91c0: Fix stale --all --json
- 6d87faa: hide empty sections in preview when using status(), fixes #15
- d8184da: After successfully applying a stash, the default answer is Y to drop the stash
- 316a2f8: pr offers to commit and push if there are uncommited changes, fixes #26

## 1.5.0

### Minor Changes

- cba8b0c: Add changeset to respository
- de5072b: Improve automated release command
- f094076: Fix switch bug when filter has no matches
- ab627b0: Ensure cleanup of temp files on program exit in stale command
- d56830d: Fix stale --all --json to respect --all flag
- 4e38ef7: Hide empty sections in preview when using status command

### Patch Changes

- d8184da: After successfully applying a stash, the default answer is Y to drop the stash

## 1.4.0

### Minor Changes

- b39100d: Add -a/--all option to stale command to start in all branches mode
- 6742d94: Remove unnecessary confirmation when all changes are staged in status command
- 5931765: Only show branch prefix tip when non-empty prefix configured
- 37257c3: Allow users to clear the branch prefix in config
- 8083adf: Introduce general branch prefix configuration, not only for feature branches
- 76334a2: Reverse logic in question for disabling Jira parsing
- 60cb4d4: Implement configurable Jira issue parsing with GITBASH_CREATE_NO_ISSUE_PARSING and GITBASH_CREATE_ISSUE_PARSING_FALLBACK

## 1.3.7

### Patch Changes

- 0a28ea8: Switch directly if only one branch matches the filter

## 1.3.6

### Patch Changes

- 6e8693d: Fix readme

## 1.3.5

### Patch Changes

- b4391dc: Ask to update after branch switching when not updated
- 83f208d: Update readme

## 1.3.4

### Patch Changes

- 0b3c107: Remove blank lines
- 790aa9d: Fix broken command args parsing
- b9d904b: Mute log during fetching

## 1.3.3

### Patch Changes

- c0c21a4: Read config correctly

## 1.3.2

### Patch Changes

- 53c84f0: Fix positional arguments

## 1.3.1

### Patch Changes

- 901bd03: Don't fail when no Jira link present

## 1.3.0

### Minor Changes

- 7c8a734: Refactor and bugfix of unclosed parenthesis

## 1.2.0

### Minor Changes

- 178ab99: Refactor and add more options to commit, create and stale commands
- ef53dee: Update license
- 499fb4c: Refactoring

## 1.1.0

### Minor Changes

- fb9a6c6: Initial feature release

## 1.0.0

### Major Changes

- 0b8aa17: Bug fixes for stable release
- 118cc25: Add dependencies install
- 425dc1f: Add config to installation
- 4ef7813: Use light theme for diffs
- 5e758fb: Use delta if available for better diff viewing

## 0.2.7

### Patch Changes

- ed7f95e: Remove excessive output
- f194f58: Shell integration check

## 0.2.6

### Patch Changes

- 5b6c0b4: Add zsh compatibility

## 0.2.5

### Patch Changes

- 1c4c280: Add configuration system
- 40bdbff: Add --config option

## 0.2.4

### Patch Changes

- f65d8c2: Fix cleanup

## 0.2.3

### Patch Changes

- 3b4b549: Fix bash migration bugs

## 0.2.2

### Patch Changes

- 7a9356f: Update readme
- f7ac5b2: Fix bash migration bugs

## 0.2.1

### Patch Changes

- 2088a00: Fix version reading

## 0.2.0

### Minor Changes

- d6458ad: Add version option to all commands

## 0.1.0

### Minor Changes

- 67b431a: Initial release
- 394fee3: Improve chore commands
- ae5251e: Initial commit
