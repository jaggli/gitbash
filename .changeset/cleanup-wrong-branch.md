---
"gitbash": patch
---

`cleanup` no longer deletes the wrong branch when a branch name contains `|`: with a merged `foo|bar` and an unmerged `foo`, it force-deleted `foo`. `--json` is valid for such names too.
