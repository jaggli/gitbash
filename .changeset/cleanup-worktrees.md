---
"gitbash": minor
---

`cleanup` finds more merged branches and cleans up worktrees. With `gh` installed, branches whose pull request was merged on GitHub count as merged, also when the squash merge has commits the local branch doesn't have ("Update branch"). A merged branch in another worktree is deleted together with the worktree, and worktrees without a branch or with a missing folder are listed too. Removing a worktree with changes or untracked files needs a second confirmation; locked ones and ones that contain another worktree are never removed. `--yes` removes pre-selected worktrees as well. `--json` has a new `worktree` field; `name` is `null` for a worktree without a branch.
