# Contributing to gitbash

Thank you for your interest in contributing to gitbash! This document outlines the process and guidelines for contributing to this project.

## Getting Started

1. Fork the repository
2. Clone your fork locally
3. Create a feature or bugfix branch (see Branch Naming below)
4. Make your changes
5. Add a changeset (see Changesets below)
6. Push your branch and create a Pull Request

## Branch Naming

All contributions **must** be made through feature or bugfix branches. Direct commits to `main` won't be merged.

### Branch naming convention:
- **Feature branches**: `feature/<issue-number>-<description>` or `feature/NOISSUE-<description>`
- **Bugfix branches**: `bugfix/<issue-number>-<description>` or `bugfix/NOISSUE-<description>`

Examples:
```bash
feature/42-add-rebase-command
feature/NOISSUE-improve-error-messages
bugfix/15-fix-stale-branch-filtering
bugfix/NOISSUE-fix-typo-in-help
```

You can use the built-in `gitbash create` command to create properly formatted branches:
```bash
./bin/gitbash create
```

## Pull Requests

All contributions must be submitted via Pull Request (PR):

1. **One feature/fix per PR** - Keep PRs focused and atomic
2. **Descriptive title** - Clearly describe what the PR does
3. **Description** - Explain the motivation and implementation details
4. **Reference issues** - Link to related issues if applicable
5. **Include a changeset** - See below for details

### PR Requirements:
- [ ] Branch follows naming convention (`feature/*` or `bugfix/*`)
- [ ] Changeset has been added
- [ ] Code works as intended
- [ ] No breaking changes (unless discussed and approved)

## Changesets

We use [Changesets](https://github.com/changesets/changesets) to manage versions and changelogs. **Every PR must include a changeset.**.

### How to add a changeset:

1. After making your changes, run:
   ```bash
   npm run changeset
   ```

2. You'll be prompted to select the change type:
   - **patch** - Bug fixes, small improvements (1.0.0 → 1.0.1)
   - **minor** - New features, non-breaking changes (1.0.0 → 1.1.0)
   - **major** - Breaking changes (1.0.0 → 2.0.0)

3. Write a clear, user-facing description of the change:
   ```
   Added --all option to stale command to show all branches by default
   ```

4. A changeset file will be created in `.changeset/` - commit this with your PR:
   ```bash
   ./bin/gitbash commit "feat: Add changeset for stale command enhancement"
   ```

### Example changeset workflow:

```bash
# 1. Create your feature branch
./bin/gitbash create -t
# Pick the type (feature/bugfix), enter the issue number or press Enter for NOISSUE, then a title

# 2. Make your changes
vim commands/stale.sh

# 3. Add a changeset
npm run changeset
# Select "minor" (new feature)
# Enter: "Added --all option to stale command to start in all branches mode"

# 4. Commit everything
./bin/gitbash commit "feat: add --all option to stale command"

# 5. Push and create PR
./bin/gitbash pr -p
```

### What happens to changesets:

Releases run only in GitHub Actions ([release.yml](../.github/workflows/release.yml)), never from a laptop:

1. When your PR is merged, its changeset lands on `main`.
2. The Release workflow runs CI, then opens (or updates) the **`chore: release vX.Y.Z`** pull request: `changeset version` bumps `package.json` and adds the CHANGELOG.md section. More merged changesets are added to the same pull request.
3. On the release pull request, approve its CI run ("Approve workflows to run"): runs for pull requests opened by GitHub Actions wait for a maintainer. Merging it **stages** the version on npm with [trusted publishing](https://docs.npmjs.com/trusted-publishers) (no npm token, with provenance) and creates a draft GitHub release (no tag yet, not visible to `gitbash --update`).
4. A maintainer reviews and approves the staged version on npmjs.com or with `npm stage approve` ([staged publishing](https://docs.npmjs.com/staged-publishing/), needs 2FA; the workflow cannot approve).
5. Run `gh workflow run release.yml`: it sees the version live on npm and publishes the GitHub release, which creates the `vX.Y.Z` tag. A scheduled run does the same, but GitHub starts those only a few times a day (and not at all after 60 days without activity in the repository).
6. If a run fails, re-run it: finished steps are skipped. To re-stage a rejected version, delete its draft release and re-run.

## Development Guidelines

### Testing your changes:
```bash
# Run the test suite (bats, installed with npm install)
npm test

# Run it with a specific bash, e.g. macOS's bash 3.2
GB_BASH=/bin/bash npm test

# Lint
shellcheck -x bin/gitbash commands/*.sh

# Try a command directly
./bin/gitbash stale --all
```

Tests live in `test/*.bats`. Each test gets its own temporary repository with a local bare remote (`test/helpers/setup.bash`). fzf is replaced by a stub that records its arguments and answers from a plan (`test/helpers/bin/fzf`); `test/fzf_real.bats` drives the real fzf in a pseudo-terminal. Add a test for every bug fix. Write `[[ ... ]]` checks that are not the last line of a test as `[[ ... ]] || false`: bats running on bash 3.2 ignores a failing `[[ ]]` otherwise.

CI runs shellcheck and the tests on Ubuntu (bash 5), macOS (bash 3.2 and 5) and Windows (Git Bash). Scripts must keep LF line endings (`.gitattributes` enforces it).

### Code style:
- Follow existing bash script conventions; scripts must work with bash 3.2
- Commands run in a bash subprocess started by `bin/gitbash`; use the helpers in `commands/_utils.sh` (`run_fzf`, `gb_confirm`, `gb_sync_and_push`, `gb_base_branch`, ...)
- shellcheck must pass
- Keep functions focused and well-documented
- Include help text for new commands/options
- Keep the readme updated and as terse as possible

### Documentation:
- Update command help text (`-h, --help`) for new features
- Update README.md if adding new commands
- Add usage examples for new features

## Questions or Issues?

If you have questions or run into issues:
- Check existing issues and discussions
- Create a new issue for bugs or feature requests
- Reach out in your PR if you need guidance

Thank you for contributing! 🎉 You rock!
