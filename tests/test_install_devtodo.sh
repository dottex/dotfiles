#!/usr/bin/env bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP_DIR=$(mktemp -d)
FIND_BIN=$(command -v find)
trap '"$FIND_BIN" "$TMP_DIR" -depth -delete' EXIT
mkdir -p "$TMP_DIR/bin" "$TMP_DIR/home/.vim/pack/plugins/start" "$TMP_DIR/repo/tests"
cp "$SCRIPT_DIR/../install.sh" "$TMP_DIR/repo/install.sh"
cp "$SCRIPT_DIR/../.vimrc" "$SCRIPT_DIR/../.tmux.conf" "$SCRIPT_DIR/../.bash_aliases" "$TMP_DIR/repo/"

export TEST_BIN="$TMP_DIR/bin"
export TEST_HOME="$TMP_DIR/home"
export TEST_APT_LOG="$TMP_DIR/apt.log"

for tool in bash date dirname mkdir touch cmp cp grep chmod ls wc head basename uname cut awk ln mktemp mv rm cat; do
    ln -s "$(command -v "$tool")" "$TEST_BIN/$tool"
done

cat > "$TEST_BIN/mock" <<'EOF'
#!/usr/bin/env bash
case "${0##*/}" in
    id) echo 1234 ;;
    whoami) echo testuser ;;
    getent) printf 'testuser:x:1234:1234::%s:/bin/bash\n' "$TEST_HOME" ;;
    sudo)
        if [ "$1" = -n ]; then shift; fi
        exec "$@"
        ;;
    npm)
        if [ "$1" = config ] && [ "$2" = get ]; then
            case "$3" in
                userconfig) echo "$TEST_HOME/.npmrc" ;;
                prefix) echo "$TEST_HOME/.npm-global" ;;
            esac
        else
            echo "test version"
        fi
        ;;
    apt-get)
        printf '%s\n' "$*" >> "$TEST_APT_LOG"
        if [ "$1" = install ]; then
            case " $* " in
                *" devtodo "*) ln -s "$TEST_BIN/mock" "$TEST_BIN/todo" ;;
                *) exit 1 ;;
            esac
        fi
        ;;
    *) echo "test version" ;;
esac
EOF
chmod +x "$TEST_BIN/mock"
for tool in id whoami getent sudo apt-get timew tmux fzf git curl wget unzip vim node npm tb ghq; do
    ln -s "$TEST_BIN/mock" "$TEST_BIN/$tool"
done

for plugin in vim-sensible vim-surround vim-commentary vim-fugitive vim-repeat vimwiki vim-wakatime fzf fzf.vim; do
    mkdir "$TEST_HOME/.vim/pack/plugins/start/$plugin"
done

export HOME="$TEST_HOME"
export PATH="$TEST_BIN"

CODESPACES=true bash "$TMP_DIR/repo/install.sh" > /dev/null
test -x "$TEST_BIN/todo"
grep -q '^install .* devtodo ' "$TEST_APT_LOG"

bash "$TMP_DIR/repo/install.sh" --all > /dev/null
test "$(grep -c '^install ' "$TEST_APT_LOG")" -eq 1
test ! -e "$TEST_HOME/.todo"

echo "Devtodo installer regression checks passed"
