---
"gitbash": minor
---

`create` reads the issue key from more links (Jira `/issues/KEY`, and the first `KEY-123` in the URL of other trackers such as Linear); a link without a key no longer ends up in the branch name. Titles longer than 60 characters are cut at a word. New `-n|--no-issue` takes all words as the title, for a first word like `utf-8` that looks like an issue key.
