---
"gitbash": patch
---

`cleanup` knows about worktrees: a branch checked out in another worktree is marked "in worktree", never pre-selected, and skipped with the reason instead of being reported as "not merged". When git refuses to delete a branch, its message is shown. Classifying branches is about three times faster in repositories with many local branches.
