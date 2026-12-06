---
"gitbash": patch
---

`stale --json` applies `--my` and the filter words (before, they were ignored), and builds its list about three times faster on remotes with thousands of branches. Deleting several branches uses one push instead of one per branch, and reports the remote's reason for each branch it refused.
