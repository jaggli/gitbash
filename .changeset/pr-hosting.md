---
"gitbash": minor
---

`pr` detects the hosting service from the remote's host name instead of the whole URL: a GitHub repository named `gitlab-runner-config` no longer gets a GitLab link. New setting `GITBASH_HOSTING` (`auto`, `github`, `gitlab`, `bitbucket`, `azure`) for a self-hosted GitLab on a name without "gitlab" in it. With `GITBASH_BASE_BRANCH` set, the create page targets that branch instead of the repository's default.
