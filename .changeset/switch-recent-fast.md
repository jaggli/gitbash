---
"gitbash": minor
---

`switch` lists the most recently committed branches first (the current branch last) instead of alphabetically, and `switch -` goes back to the previous branch. Building the list no longer starts a process per branch: with 2,000 remote branches it took 4.6 s and now takes a fraction of that. A search word that matches known branches switches or opens the picker without contacting the remote first; the remote is only asked when nothing matches or the filter is a whole branch name with a `/`. `Del` on a branch checked out in another worktree shows git's reason instead of offering a force-delete that fails too.
