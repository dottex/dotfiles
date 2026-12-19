#!/usr/bin/env bash

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TMP_DIR=$(mktemp -d)
trap 'find "$TMP_DIR" -depth -delete' EXIT

# ----------------------------------------------------------------------------
# 1. Repository VERSION and CHANGELOG.md integrity
# ----------------------------------------------------------------------------
test -f "$REPO_DIR/VERSION"
CURRENT_VERSION=$(tr -d '[:space:]' < "$REPO_DIR/VERSION")
[[ "$CURRENT_VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]

test -f "$REPO_DIR/CHANGELOG.md"
grep -qx '## \[Unreleased\]' "$REPO_DIR/CHANGELOG.md"
grep -Fq "## [${CURRENT_VERSION}]" "$REPO_DIR/CHANGELOG.md"

# ----------------------------------------------------------------------------
# 2. CLI --version / -v flags on install.sh, doctor.sh, and release.sh
# ----------------------------------------------------------------------------
EMPTY_HOME="$TMP_DIR/empty-home"
mkdir -p "$EMPTY_HOME"

for flag in --version -v; do
    INSTALL_VER=$(HOME="$EMPTY_HOME" bash "$REPO_DIR/install.sh" "$flag" </dev/null)
    [ "$INSTALL_VER" = "dotfiles v${CURRENT_VERSION}" ]
    DOCTOR_VER=$(HOME="$EMPTY_HOME" bash "$REPO_DIR/doctor.sh" "$flag" </dev/null)
    [ "$DOCTOR_VER" = "dotfiles v${CURRENT_VERSION}" ]
done
test -z "$(find "$EMPTY_HOME" -mindepth 1 -print)"

for flag in --help -h; do
    RELEASE_HELP=$(bash "$REPO_DIR/release.sh" "$flag")
    [[ "$RELEASE_HELP" == *"Usage: ./release.sh"* ]]
done

[ "$(bash "$REPO_DIR/release.sh" --current)" = "$CURRENT_VERSION" ]

# ----------------------------------------------------------------------------
# 3. release.sh behavior in an isolated Git repository
# ----------------------------------------------------------------------------
TEST_REPO="$TMP_DIR/repo"
mkdir -p "$TEST_REPO"
cp "$REPO_DIR/release.sh" "$TEST_REPO/release.sh"
printf '0.8.0\n' > "$TEST_REPO/VERSION"
cat > "$TEST_REPO/CHANGELOG.md" <<'EOF'
# Changelog

## [Unreleased]

### Added
- Example unreleased feature

## [0.8.0] - 2026-12-19

### Added
- Initial tracked release

[Unreleased]: https://github.com/dottex/dotfiles/compare/v0.8.0...HEAD
[0.8.0]: https://github.com/dottex/dotfiles/compare/v1.0-legacy...v0.8.0
EOF

git -C "$TEST_REPO" init -q -b main
git -C "$TEST_REPO" config user.name testuser
git -C "$TEST_REPO" config user.email test@example.invalid
git -C "$TEST_REPO" add release.sh VERSION CHANGELOG.md
git -C "$TEST_REPO" commit -q -m "initial"
git -C "$TEST_REPO" tag -a v0.8.0 -m "Release v0.8.0"

INITIAL_HEAD=$(git -C "$TEST_REPO" rev-parse HEAD)

# Dry-run previews do not mutate files, branches, or tags
DRY_PATCH=$(bash "$TEST_REPO/release.sh" patch --dry-run --date 2026-12-20)
[[ "$DRY_PATCH" == *"0.8.1 (v0.8.1)"* && "$DRY_PATCH" == *"release/v0.8.1"* ]]
DRY_PR=$(bash "$TEST_REPO/release.sh" patch --pr --dry-run --date 2026-12-20)
[[ "$DRY_PR" == *"open a GitHub PR targeting main"* ]]
DRY_MINOR=$(bash "$TEST_REPO/release.sh" minor --dry-run --date 2026-12-20)
[[ "$DRY_MINOR" == *"0.9.0 (v0.9.0)"* ]]
DRY_MAJOR=$(bash "$TEST_REPO/release.sh" major --dry-run --date 2026-12-20)
[[ "$DRY_MAJOR" == *"1.0.0 (v1.0.0)"* ]]
DRY_EXPLICIT=$(bash "$TEST_REPO/release.sh" 0.9.5 --dry-run --date 2026-12-20)
[[ "$DRY_EXPLICIT" == *"0.9.5 (v0.9.5)"* ]]

[ "$(tr -d '[:space:]' < "$TEST_REPO/VERSION")" = "0.8.0" ]
[ "$(git -C "$TEST_REPO" rev-parse HEAD)" = "$INITIAL_HEAD" ]
[ "$(git -C "$TEST_REPO" symbolic-ref --short HEAD)" = "main" ]
[ "$(git -C "$TEST_REPO" tag -l)" = "v0.8.0" ]

# Error cases must fail without mutating state
for bad_args in "" "--current 0.8.1" "v0.9.0" "01.0.0" "0.8" "0.8.0" "0.7.9" "patch --date 2026/12/20" "patch --allow-dirty" "patch --no-commit --tag" "patch --no-commit --pr" "patch --current-branch --pr" "--unknown"; do
    read -r -a arg_list <<< "$bad_args"
    if bash "$TEST_REPO/release.sh" "${arg_list[@]}" >/dev/null 2>&1; then
        echo "Expected release.sh $bad_args to fail" >&2
        exit 1
    fi
done

# Dirty tree rejection
printf 'untracked\n' > "$TEST_REPO/dirty.txt"
if bash "$TEST_REPO/release.sh" patch --skip-tests >/dev/null 2>&1; then
    echo "Expected release.sh to reject dirty working tree" >&2
    exit 1
fi
rm -f "$TEST_REPO/dirty.txt"

# Existing tag rejection
git -C "$TEST_REPO" tag v0.8.1
if bash "$TEST_REPO/release.sh" patch --skip-tests >/dev/null 2>&1; then
    echo "Expected release.sh to reject existing tag v0.8.1" >&2
    exit 1
fi
git -C "$TEST_REPO" tag -d v0.8.1 >/dev/null

# Existing release branch rejection
git -C "$TEST_REPO" branch release/v0.8.1
if bash "$TEST_REPO/release.sh" patch --skip-tests >/dev/null 2>&1; then
    echo "Expected release.sh to reject existing branch release/v0.8.1" >&2
    exit 1
fi
git -C "$TEST_REPO" branch -D release/v0.8.1 >/dev/null

# Default PR-first patch bump (0.8.0 -> 0.8.1): creates release/v0.8.1, leaves main untouched, no local tag
bash "$TEST_REPO/release.sh" patch --skip-tests --date 2026-12-20 >/dev/null
[ "$(git -C "$TEST_REPO" symbolic-ref --short HEAD)" = "release/v0.8.1" ]
[ "$(git -C "$TEST_REPO" rev-parse main)" = "$INITIAL_HEAD" ]
[ "$(tr -d '[:space:]' < "$TEST_REPO/VERSION")" = "0.8.1" ]
[ "$(git -C "$TEST_REPO" log -1 --pretty=%s)" = "chore(release): v0.8.1" ]
if git -C "$TEST_REPO" rev-parse -q --verify refs/tags/v0.8.1 >/dev/null; then
    echo "Expected default PR-first release.sh not to create local tag v0.8.1" >&2
    exit 1
fi
grep -qx '## \[Unreleased\]' "$TEST_REPO/CHANGELOG.md"
grep -qx '## \[0.8.1\] - 2026-12-20' "$TEST_REPO/CHANGELOG.md"
grep -qxF '[Unreleased]: https://github.com/dottex/dotfiles/compare/v0.8.1...HEAD' "$TEST_REPO/CHANGELOG.md"
grep -qxF '[0.8.1]: https://github.com/dottex/dotfiles/compare/v0.8.0...v0.8.1' "$TEST_REPO/CHANGELOG.md"

# Verify unreleased item ended up under [0.8.1] before [0.8.0]
awk '
    /^## \[0\.8\.1\]/ { in_81 = 1; next }
    /^## \[0\.8\.0\]/ { in_81 = 0 }
    in_81 && /- Example unreleased feature/ { found = 1 }
    END { exit !found }
' "$TEST_REPO/CHANGELOG.md"

# Minor bump with --current-branch --tag (0.8.1 -> 0.9.0) commits in place and creates annotated tag
bash "$TEST_REPO/release.sh" minor --current-branch --tag --skip-tests --date 2026-12-21 >/dev/null
[ "$(git -C "$TEST_REPO" symbolic-ref --short HEAD)" = "release/v0.8.1" ]
[ "$(tr -d '[:space:]' < "$TEST_REPO/VERSION")" = "0.9.0" ]
[ "$(git -C "$TEST_REPO" cat-file -t v0.9.0)" = "tag" ]
[ "$(git -C "$TEST_REPO" describe --tags --exact-match HEAD)" = "v0.9.0" ]

# Major bump with --current-branch --tag (0.9.0 -> 1.0.0)
bash "$TEST_REPO/release.sh" major --current-branch --tag --skip-tests --date 2026-12-22 >/dev/null
[ "$(tr -d '[:space:]' < "$TEST_REPO/VERSION")" = "1.0.0" ]
[ "$(git -C "$TEST_REPO" describe --tags --exact-match HEAD)" = "v1.0.0" ]

# Explicit version on new release branch (1.0.0 -> 1.2.3)
bash "$TEST_REPO/release.sh" 1.2.3 --skip-tests --date 2026-12-23 >/dev/null
[ "$(git -C "$TEST_REPO" symbolic-ref --short HEAD)" = "release/v1.2.3" ]
[ "$(tr -d '[:space:]' < "$TEST_REPO/VERSION")" = "1.2.3" ]
[ "$(git -C "$TEST_REPO" log -1 --pretty=%s)" = "chore(release): v1.2.3" ]
if git -C "$TEST_REPO" rev-parse -q --verify refs/tags/v1.2.3 >/dev/null; then
    echo "Expected branch release not to create local tag v1.2.3" >&2
    exit 1
fi

# --no-commit updates files only without switching branches, committing, or tagging
BEFORE_NO_COMMIT=$(git -C "$TEST_REPO" rev-parse HEAD)
BEFORE_BRANCH=$(git -C "$TEST_REPO" symbolic-ref --short HEAD)
bash "$TEST_REPO/release.sh" patch --no-commit --skip-tests --date 2026-12-24 >/dev/null
[ "$(tr -d '[:space:]' < "$TEST_REPO/VERSION")" = "1.2.4" ]
[ "$(git -C "$TEST_REPO" rev-parse HEAD)" = "$BEFORE_NO_COMMIT" ]
[ "$(git -C "$TEST_REPO" symbolic-ref --short HEAD)" = "$BEFORE_BRANCH" ]
if git -C "$TEST_REPO" rev-parse -q --verify refs/tags/v1.2.4 >/dev/null; then
    echo "Expected --no-commit to skip creating v1.2.4" >&2
    exit 1
fi

# Pre-release test gate blocks release when tests fail
GATE_REPO="$TMP_DIR/gate-repo"
mkdir -p "$GATE_REPO/tests"
cp "$REPO_DIR/release.sh" "$GATE_REPO/release.sh"
printf '0.8.0\n' > "$GATE_REPO/VERSION"
cat > "$GATE_REPO/tests/test_versioning.sh" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
git -C "$GATE_REPO" init -q
git -C "$GATE_REPO" config user.name testuser
git -C "$GATE_REPO" config user.email test@example.invalid
git -C "$GATE_REPO" add release.sh VERSION tests/test_versioning.sh
git -C "$GATE_REPO" commit -q -m "initial"

if bash "$GATE_REPO/release.sh" patch >/dev/null 2>&1; then
    echo "Expected failing pre-release test gate to block release" >&2
    exit 1
fi
[ "$(tr -d '[:space:]' < "$GATE_REPO/VERSION")" = "0.8.0" ]

# ----------------------------------------------------------------------------
# 4. tmux status bar displays version at launch and updates only on reload
# ----------------------------------------------------------------------------
if command -v tmux >/dev/null 2>&1; then
    TMUX_TEST_HOME="$TMP_DIR/tmux-home"
    TMUX_SOCK="$TMP_DIR/tmux-ver.sock"
    mkdir -p "$TMUX_TEST_HOME/.local/state/dotfiles"
    printf '%s\n' "$CURRENT_VERSION" > "$TMUX_TEST_HOME/.local/state/dotfiles/version"
    cp "$REPO_DIR/.tmux.conf" "$TMUX_TEST_HOME/.tmux.conf"

    # Clean source-file produces no warnings or errors (both with and without version file)
    TMUX_PARSE_OUT="$TMP_DIR/tmux-parse.out"
    HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" -f /dev/null start-server \; source-file "$TMUX_TEST_HOME/.tmux.conf" \; kill-server >"$TMUX_PARSE_OUT" 2>&1
    test ! -s "$TMUX_PARSE_OUT"
    HOME="$EMPTY_HOME" tmux -S "$TMUX_SOCK" -f /dev/null start-server \; source-file "$TMUX_TEST_HOME/.tmux.conf" \; kill-server >"$TMUX_PARSE_OUT" 2>&1
    test ! -s "$TMUX_PARSE_OUT"

    # Launch tmux with CURRENT_VERSION -> status-right renders v<CURRENT_VERSION>
    HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" -f "$TMUX_TEST_HOME/.tmux.conf" new-session -d -s vercheck
    RENDERED=$(HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" display-message -p '#{T:status-right}')
    [[ "$RENDERED" == *"v${CURRENT_VERSION}  "* ]]

    # Updating version file on disk does NOT change running tmux until reload
    printf '0.9.0\n' > "$TMUX_TEST_HOME/.local/state/dotfiles/version"
    RENDERED_BEFORE_RELOAD=$(HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" display-message -p '#{T:status-right}')
    [[ "$RENDERED_BEFORE_RELOAD" == *"v${CURRENT_VERSION}  "* ]]
    [[ "$RENDERED_BEFORE_RELOAD" != *"v0.9.0"* ]]

    # Reloading config updates status-right to the new version
    HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" source-file "$TMUX_TEST_HOME/.tmux.conf"
    RENDERED_AFTER_RELOAD=$(HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" display-message -p '#{T:status-right}')
    [[ "$RENDERED_AFTER_RELOAD" == *"v0.9.0  "* ]]

    # Malformed version clears @dotfiles_version on reload
    printf '%s\n' '-bad-version' > "$TMUX_TEST_HOME/.local/state/dotfiles/version"
    HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" source-file "$TMUX_TEST_HOME/.tmux.conf"
    RENDERED_BAD=$(HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" display-message -p '#{T:status-right}')
    [[ "$RENDERED_BAD" != *"-bad-version"* && "$RENDERED_BAD" != *"v0.9.0"* ]]

    # Missing version file clears @dotfiles_version cleanly on reload
    rm -f "$TMUX_TEST_HOME/.local/state/dotfiles/version"
    HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" source-file "$TMUX_TEST_HOME/.tmux.conf"
    RENDERED_MISSING=$(HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" display-message -p '#{T:status-right}')
    [[ "$RENDERED_MISSING" != *"v${CURRENT_VERSION}"* ]]

    HOME="$TMUX_TEST_HOME" tmux -S "$TMUX_SOCK" kill-server >/dev/null 2>&1 || true
fi

echo "Versioning and release checks passed"
