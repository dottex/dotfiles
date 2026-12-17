# Universal Fast Development Environment & Dotfiles

A lightweight, fast, and idempotent environment bootstrap system designed to work seamlessly across:
- 🪟 **Windows Subsystem for Linux (WSL 2)** (Ubuntu / Debian)
- 🚀 **GitHub Codespaces** (native dotfiles support)
- 💻 **ChromeOS (Crostini Linux)**
- ☁️ **Google Cloud Shell** (automatic `.customize_environment`)
- ⚡ **Ephemeral & Temporary Linux VMs** (Ubuntu / Debian / AWS / GCP)

---

## 📦 What's Included

| Component | Installed tools and configuration files | Details |
| :--- | :--- | :--- |
| **System utilities** | `timew` (Timewarrior), `fzf`, `git`, `curl`, `wget`, `unzip`, `vim` | Installed from apt when missing |
| **Tasks & Notes** | `tb` (Taskbook) | Installed globally with npm |
| **Repo Manager** | `ghq` | Installed to `~/.local/bin` |
| **Node / NPM** | `node`, `npm` | Uses active NVM when detected; system Node uses `~/.npm-global` for global packages |
| **Vim** | `~/.vimrc` | Copied from the repository; configures editor behavior, fzf mappings, and Vimwiki |
| **Vim plugins** | `~/.vim/pack/plugins/start/{vim-sensible,vim-surround,vim-commentary,vim-fugitive,vim-repeat,vimwiki,vim-wakatime,fzf,fzf.vim}` | Installed as native Vim packages |
| **Bash** | `~/.bash_aliases`, updates to `~/.bashrc` and `~/.profile` | Aliases/helpers, PATH setup, and sourcing `.bash_aliases` |
| **tmux** | `~/.tmux.conf` | Copied from the repository; standalone visual and terminal configuration |
| **Timewarrior** | `~/.config/timewarrior/`, `~/.local/share/timewarrior/data/` | Config and data directories initialized |
| **Vimwiki** | `~/wiki/` | Markdown wiki directory initialized by the installer |

---

## 🚀 Quick Start / Installation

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

### 4. Google Cloud Shell
In Google Cloud Shell, `.customize_environment` runs automatically as `root` every time your environment boots:
```bash
# Clone to ~/dotfiles and link the customization script:
git clone https://github.com/<username>/dotfiles.git ~/dotfiles
ln -sf ~/dotfiles/.customize_environment ~/.customize_environment
```
To run it immediately in Cloud Shell:
```bash
sudo ~/.customize_environment
source ~/.bashrc
```

### 5. Ephemeral / Temporary Cloud VMs (One-Liner)
When spinning up a quick temporary instance on AWS, GCP, or DigitalOcean:
```bash
git clone https://github.com/<username>/dotfiles.git ~/dotfiles && ~/dotfiles/install.sh && source ~/.bashrc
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

### Daily Helper Command
```bash
today
```
Prints your current Taskbook list and your Timewarrior summary for today side-by-side.

---

## 📁 Repository Structure
```
.
├── install.sh                  # Main idempotent installer
├── .customize_environment      # Google Cloud Shell root startup hook
├── .vimrc                      # Sensible Vim config with Vimwiki & plugins
├── .bash_aliases               # Shell shortcuts, PATH export, and helpers
└── README.md                   # Documentation and cheat sheet
```
