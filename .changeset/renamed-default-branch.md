---
"gitbash": patch
---

A default branch renamed on the remote (`main` → `trunk`) no longer breaks `update` and `create`: they ask the remote for the new default branch instead of failing with "couldn't find remote ref" or branching from the outdated local `main`. `cleanup`, `stale` and `reset-repo` repair the stored `origin/HEAD` when they fetch.
