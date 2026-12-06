---
"gitbash": minor
---

Settings in the environment win over the config files, so `GITBASH_BASE_BRANCH=develop update` works for a single run. Before, any config file that set the key (also to an empty value, as `gitbash --config` writes) silently won. Empty variables are ignored, and branches protected by a repository's `.gitbashrc` stay protected.
