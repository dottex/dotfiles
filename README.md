# Universal Fast Development Environment & Dotfiles

A lightweight, fast, and idempotent environment bootstrap system designed to work seamlessly across:
- 🪟 **Windows Subsystem for Linux (WSL 2)** (Ubuntu / Debian)
- 🚀 **GitHub Codespaces** (native dotfiles support)
- 💻 **ChromeOS (Crostini Linux)**
- ⚡ **Ephemeral & Temporary Linux VMs** (Ubuntu / Debian / AWS / GCP)

---

## 📦 What's Included

| Component | Installed tools and configuration files | Details |
| :--- | :--- | :--- |
| **System utilities** | `timew` (Timewarrior), `fzf`, `git`, `curl`, `wget`, `unzip`, `vim` | Installed from apt when missing |
| **Tasks & Notes** | `tb` (Taskbook), `todo` (devtodo) | Taskbook is installed with npm; devtodo is installed from apt |
| **Repo Manager** | `ghq` | Installed to `~/.local/bin` |
| **Node / NPM** | `node`, `npm` | Uses active NVM when detected; system Node uses `~/.npm-global` for global packages |
| **Vim** | `~/.vimrc` | Copied from the repository; configures editor behavior, fzf mappings, and Vimwiki |
| **Vim plugins** | `~/.vim/pack/plugins/start/{vim-sensible,vim-surround,vim-commentary,vim-fugitive,vim-repeat,vimwiki,vim-wakatime,fzf,fzf.vim}` | Installed as native Vim packages |
| **Bash** | `~/.bash_aliases`, updates to `~/.bashrc` and `~/.profile` | Aliases/helpers, PATH setup, and sourcing `.bash_aliases` |
| **tmux** | `tmux`, `~/.tmux.conf` | Installed from apt when missing; standalone visual and terminal configuration copied from the repository |
| **Timewarrior** | `~/.config/timewarrior/`, `~/.local/share/timewarrior/data/` | Config and data directories initialized |
| **Vimwiki** | `~/wiki/` | Markdown wiki directory initialized by the installer |

---

## 🚀 Quick Start / Installation

### Select components

On local systems, `./install.sh` opens an interactive selector with nothing preselected. In Codespaces, it installs everything unattended. Other non-interactive environments must specify `--only` or `--all`.

```bash
./install.sh --only vimrc,tmux --dry-run  # Preview
./install.sh --only vimrc,tmux            # Install only these configs
./install.sh --all --yes                  # Full unattended install
```

Components are `vimrc`, `tmux`, `bash` (aliases and shell startup files), `tools` (packages and user tools), and `vim-plugins`. Selecting plugins alone requires Git to be installed already. Config-only installs do not install packages or Vim plugins, so some Vim features may be unavailable; `doctor.sh` may report unselected tools as missing.

Unmodified dotfiles previously installed by this repository (verified via SHA-256 checksums stored in `~/.local/state/dotfiles/checksums` or matching a prior committed version in this repository's Git history) are updated directly without creating a backup. Locally modified or unmanaged configs receive unique timestamped backups alongside the originals, and unchanged files are not backed up again. Existing symlinks to replaced dotfiles are always backed up as links; symlinked shell startup or npm config files that need editing are refused rather than modifying their targets.

### 1. Windows Subsystem for Linux (WSL 2)
Use an Ubuntu or Debian WSL distribution. Run these commands inside the Linux shell (not PowerShell):
```bash
git clone https://github.com/<username>/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh
source ~/.bashrc
```

### 2. GitHub Codespaces
GitHub Codespaces automatically discovers and installs dotfiles repositories:
1. Push this repository to GitHub (e.g. `github.com/<username>/dotfiles`).
2. In your GitHub account settings, go to **Settings > Codespaces > Dotfiles**.
3. Select your dotfiles repository and enable **"Automatically install dotfiles"**.
4. Every new Codespace you launch will automatically run `install.sh`.

### 3. ChromeOS (Crostini Linux) & Local Machines
Clone and run the installer:
```bash
git clone https://github.com/<username>/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh
source ~/.bashrc
```

### 4. Ephemeral / Temporary Cloud VMs (One-Liner)
When spinning up a quick temporary instance on AWS, GCP, or DigitalOcean:
```bash
git clone https://github.com/<username>/dotfiles.git ~/dotfiles && ~/dotfiles/install.sh --all --yes && source ~/.bashrc
```

---

## 🛠️ Quick Reference & Cheat Sheet

### Taskbook (`tb`)
```bash
tb                  # View all tasks and notes
tb -t "Buy coffee"  # Create a new task
tb -n "Project idea"# Create a new note
tb -c 1             # Check / uncheck task #1
tb -s 1             # Star / unstar item #1
tb -d 1             # Delete item #1
tb -l               # Show by timeline
```

### Devtodo (`todo`)

Devtodo manages a `.todo` database in the current directory by default.

```bash
todo                 # Show the current directory's tasks
todo --add "Review"  # Add a task
todo --done 1        # Mark task 1 as done
```

### Timewarrior (`tw` / `timew`)
```bash
tw start Project    # Start tracking time on 'Project'
tw stop             # Stop tracking
tw summary :today   # View summary of time spent today
tw summary :week    # View summary of time spent this week
tw track 9am - 11am Project # Track a past block of time
```

### Vim & Vimwiki
- Run `wiki` or inside Vim press `<Leader>ww` (Space + w + w) to open your personal wiki index at `~/wiki/index.md`.
- Press `Enter` on any text `[[Topic]]` to jump to or create that note.
- `gcc` in normal mode or `gc` in visual mode toggles comments (via `vim-commentary`).
- `ysiw"` surrounds the current word in quotes (via `vim-surround`).
- `:G` opens Git status (via `vim-fugitive`).

### tmux
- Press `Ctrl+b` then `R` (`Shift+R`) inside tmux to reload `~/.tmux.conf` without overriding the default `Ctrl+b, r` (`refresh-client`).
- The right side of the tmux status bar displays the installed dotfiles version from `~/.local/state/dotfiles/version` (e.g. `v0.8.0`) captured when tmux launches, and refreshes it when the configuration is reloaded (`Ctrl+b, R`).

### Daily Helper Command
```bash
today
```
Prints your current Taskbook list and your Timewarrior summary for today side-by-side.

---

## 🏷️ Versioning & Releases

This repository follows [Semantic Versioning](https://semver.org/) (`MAJOR.MINOR.PATCH`) with annotated `vX.Y.Z` Git tags (tracked in `VERSION` and `CHANGELOG.md`). Versions in the `0.x.y` series represent active pre-1.0 usage; the historical pre-rewrite setup is preserved under the `v1.0-legacy` tag.

### Check version
```bash
./install.sh --version   # Show repository dotfiles version
./doctor.sh --version    # Show repository dotfiles version
./doctor.sh              # Compare installed version (~/.local/state/dotfiles/version) against repo
```

### Cut a new release
```bash
./release.sh --current         # Print current version
./release.sh patch --dry-run   # Preview a patch bump (e.g. 0.8.0 -> 0.8.1)
./release.sh minor             # Create release/vX.Y.Z branch, bump VERSION & CHANGELOG.md, and commit
./release.sh minor --pr        # Same as above, plus push the branch and open a PR into main
```

Merging a PR with an unreleased `VERSION` (and matching `CHANGELOG.md` entry) into `main` automatically triggers `.github/workflows/release.yml`, which runs the full end-to-end test suite on Ubuntu `latest` and `22.04`, creates and pushes the annotated `vX.Y.Z` tag on `main`, and publishes the GitHub Release. Manual `vX.Y.Z` tag pushes on `main` are also supported and validated.

## 🔒 Privacy Leakage Checks

Run the redacted privacy scanner before publishing changes:

```bash
./privacy-check.sh --all
./privacy-check.sh --files
./privacy-check.sh --history
./privacy-check.sh --identity
```

The scanner checks tracked files, committed history, GitHub workflow/configuration files, Git remotes, and local Git/GitHub identity settings. High-risk credentials fail the check; lower-confidence personal-data and identity findings warn without printing matched values. When `gh` is authenticated, it derives the account's anonymous `users.noreply.github.com` address and warns if `git config user.email` does not match it. GitHub Actions runs the same check for pushes and pull requests, and the custom `.github/agents/privacy-leakage.agent.md` provides the review instructions for an agent or pre-commit integration.

History scans need a full clone and stop with an error in a shallow one. Findings are reported as `COMMIT:PATH:LINE`. To suppress a reviewed false positive, add `privacy-check: allow` in a comment on that line, or add a path pattern to `.privacy-scanignore`. For lines already committed, use the reported `COMMIT:PATH` as the pattern. Rotate real credentials instead of suppressing them.

---

## 📁 Repository Structure
```
.
├── VERSION                     # Single source of truth for current SemVer version
├── CHANGELOG.md                # Release history (Keep a Changelog format)
├── install.sh                  # Main idempotent installer
├── doctor.sh                   # Environment diagnostics and version health report
├── release.sh                  # Version bump, changelog, and annotated tag helper
├── privacy-check.sh            # Redacted credential, PII, and GitHub identity scanner
├── .vimrc                      # Sensible Vim config with Vimwiki & plugins
├── .tmux.conf                  # Standalone tmux visual and reload configuration
├── .bash_aliases               # Shell shortcuts, PATH export, and helpers
├── tests/                      # Automated environment and isolated regression tests
└── README.md                   # Documentation and cheat sheet
```
