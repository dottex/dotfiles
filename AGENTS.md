# Repository Guide

This is a shell-based, idempotent development-environment bootstrap repository. It contains dotfiles and installers for Linux environments including WSL 2 (Ubuntu/Debian), GitHub Codespaces, ChromeOS/Crostini, and ephemeral Linux VMs.

## Build, test, and lint

There is no compile or package build. The primary validation is the Bash test suite.

```bash
# Full environment test suite
./tests/run_tests.sh

# Isolated status-report regression checks
bash tests/test_doctor.sh

# Isolated devtodo installer regression checks
bash tests/test_install_devtodo.sh

# Isolated installer selection and backup checks
bash tests/test_installer.sh

# Isolated bash aliases helper checks
bash tests/test_bash_aliases.sh

# Isolated versioning and release helper checks
bash tests/test_versioning.sh

# Isolated privacy scanner checks
bash tests/test_privacy_check.sh

# Single shell syntax check
bash -n install.sh
bash -n doctor.sh
bash -n release.sh
bash -n privacy-check.sh
bash -n tests/run_tests.sh
bash -n tests/test_helpers.sh
bash -n tests/test_doctor.sh
bash -n tests/test_install_devtodo.sh
bash -n tests/test_installer.sh
bash -n tests/test_bash_aliases.sh
bash -n tests/test_versioning.sh
bash -n tests/test_privacy_check.sh
bash -n .bash_aliases

# Status-report smoke checks
./doctor.sh --help
./doctor.sh --version
./doctor.sh --summary
./doctor.sh --json
./doctor.sh
```

There is no test-name or test-number filter in `tests/run_tests.sh`; run the suite for a complete result or a direct Bash syntax/status command for a focused check. The suite is environment-dependent: it expects the repository dotfiles to be installed under `$HOME`, the listed tools to exist, and Vim plugins to be present. Run `./install.sh` before testing when the target home environment has not been bootstrapped.

The test suite reruns `install.sh --all --yes` and enforces a 15-second rerun limit, so installation changes must remain idempotent and fast.

CI runs `install.sh` and `tests/run_tests.sh` on `ubuntu-latest` and `ubuntu-22.04` in `.github/workflows/test.yml`.

## Architecture

- `VERSION` stores the current Semantic Version (`X.Y.Z`) and `CHANGELOG.md` tracks release history in Keep a Changelog format.
- `release.sh` validates the repository, creates a `release/vX.Y.Z` branch by default, bumps `VERSION`, updates `CHANGELOG.md`, runs isolated checks, and commits for a PR into `main` (with optional `--pr`, `--current-branch`, `--tag`, and `--dry-run`). Merging an unreleased `VERSION` to `main` triggers `.github/workflows/release.yml` to run full end-to-end tests, create the annotated `vX.Y.Z` tag, and publish the GitHub Release.
- `install.sh` selects components interactively or via `--only`/`--all`; Codespaces defaults to unattended full installation. It detects the target user/home, installs selected tools/plugins, backs up changed configs before copying or modifying them, and records the installed version in `~/.local/state/dotfiles/version`. `--dry-run` and `--version` must not mutate the environment.
- WSL support targets Ubuntu/Debian distributions and uses the same apt-based installer path as other Debian-family environments; `doctor.sh` detects WSL through its environment variable or kernel release string.
- `.bash_aliases` defines PATH setup, shell/Git shortcuts, `fzf` bindings, and helper functions (`wiki`, `env-status`, `test-env`, `today`).
- `.vimrc` defines general Vim behavior, native plugin expectations, fzf mappings, and Vimwiki Markdown storage under `~/wiki`.
- `.tmux.conf` defines a dependency-free tmux presentation and terminal behavior.
- `doctor.sh` reports platform, repo/installed version status, tools, dotfile sync, PATH, Vim plugin, and overall environment health in full, summary, or JSON modes.
- `privacy-check.sh` scans tracked files, Git history, and Git/GitHub identity for credentials and personal data without printing matched values. `.github/workflows/privacy.yml` runs it on pushes and PRs, and `.pre-commit-hooks.yaml` exposes it to other repositories. It scans committed history, so tests must assemble fake secrets at runtime.
- `tests/test_helpers.sh` provides assertion helpers for `tests/run_tests.sh`; the suite validates syntax, repository integrity, installed tools/configuration, status output, and installer rerun speed.

The repository's source dotfiles and the copies in `$HOME` are both important. Installer behavior is considered correct when rerunning it is a no-op or near-no-op and does not overwrite locally identical configuration unnecessarily.

## Repository conventions

- Shell scripts use Bash-specific features and begin with `#!/usr/bin/env bash` or `#!/bin/bash`; retain Bash syntax rather than targeting POSIX `sh`.
- Use `set -e` for installer/test scripts and guard optional commands with explicit fallbacks or `|| true` where failure is acceptable.
- Derive repository-relative paths from `SCRIPT_DIR`/`BASH_SOURCE[0]`; do not assume the repository was cloned into a fixed location.
- Support two privilege modes. `install.sh` detects root execution, resolves the target UID 1000 or `SUDO_USER`, runs user operations via `run_as_target_user`, and uses `run_as_root` for package installation.
- Keep install operations idempotent: check first, use `cmp` before copying dotfiles, and preserve NVM/system-NPM separation.
- NVM environments take precedence and must keep npm prefix clean; otherwise configure the system Node global prefix at `$TARGET_HOME/.npm-global`.
- Install ghq, fzf, and Vim plugins under the target user's home (`~/.local/bin`, `~/.npm-global/bin`, and `~/.vim/pack/plugins/start`); keep fallback URLs/paths for tool availability.
- Dotfiles are copied to `$HOME` by the installer, not managed as symlinks. Changes belong in this repository and must stay synchronized with the installed-copy behavior in `doctor.sh` and tests.
- The test suite has no external test framework. Keep assertions in `test_helpers.sh` and add numbered sections plus `begin_test`/`pass`/`fail` calls in `run_tests.sh`.
- Status JSON must remain valid JSON and include the existing `version`, `health`, `tools`, and `vim_plugins` sections.
