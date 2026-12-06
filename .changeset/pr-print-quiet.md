---
"gitbash": patch
---

`pr --print` only prints the URL: it no longer asks to commit or push (and no longer fails in scripts when an untracked file exists). Combine it with `-p` to push first.
