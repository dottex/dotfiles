# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Redacted privacy leakage scanner (`privacy-check.sh`) for tracked files, Git history, and Git/GitHub identity, with a GitHub Actions workflow, pre-commit hook, custom review agent, and isolated tests.

## [0.8.0] - 2026-12-19

### Added
- Universal idempotent environment bootstrap supporting WSL 2 (Ubuntu/Debian), GitHub Codespaces, ChromeOS (Crostini), and Linux VMs (`install.sh`).
- Selective component installation (`--only`, `--all`, `--yes`, `--dry-run`) with timestamped backups and managed-dotfile tracking via SHA-256 checksums (`~/.local/state/dotfiles/checksums`) and Git history lookup.
- Developer tool setup including Timewarrior (`timew`), Taskbook (`tb`), devtodo (`todo`), `ghq`, `fzf`, `tmux`, and native Vim 8+ packages with Vimwiki (`~/wiki`).
- NVM auto-detection preserving version isolation alongside system Node `~/.npm-global` global prefix setup.
- Environment diagnostics CLI (`doctor.sh`) with colorized full, `--summary`, and `--json` reports covering platform, tools, dotfiles sync, PATH, Vim plugins, and version status.
- Standalone tmux configuration (`.tmux.conf`) including `prefix + R` config reload keybinding and status bar dotfiles version display.
- Bash aliases, PATH setup, `fzf` shell integration, and helper functions (`.bash_aliases`: `wiki`, `env-status`, `test-env`, `today`).
- Automated test suite (`tests/run_tests.sh` and isolated regression test scripts) with GitHub Actions CI.
- Semantic Versioning and Git tagging system: `VERSION` file, `CHANGELOG.md`, `./release.sh` helper, `--version`/`-v` flags in `install.sh` and `doctor.sh`, installed version tracking (`~/.local/state/dotfiles/version`), and tag-driven GitHub Release workflow.

### Removed
- Google Cloud Shell support.

## [1.0-legacy]

Preserved historical baseline (`v1.0-legacy` tag on `281625f`) prior to the universal environment rewrite.

[Unreleased]: https://github.com/dottex/dotfiles/compare/v0.8.0...HEAD
[0.8.0]: https://github.com/dottex/dotfiles/compare/v1.0-legacy...v0.8.0
