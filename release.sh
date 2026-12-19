#!/usr/bin/env bash
# ============================================================================
# release.sh - Semantic Versioning & Git Tag Release Helper
# Bumps VERSION, updates CHANGELOG.md, runs validation checks, commits, and
# creates an annotated vX.Y.Z git tag.
# ============================================================================

set -e

BOLD="\033[1m"
GREEN="\033[0;32m"
BLUE="\033[0;34m"
YELLOW="\033[0;33m"
RED="\033[0;31m"
RESET="\033[0m"

log_info()    { echo -e "${BLUE}[INFO]${RESET} $*"; }
log_success() { echo -e "${GREEN}[SUCCESS]${RESET} $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${RESET} $*"; }
log_error()   { echo -e "${RED}[ERROR]${RESET} $*" >&2; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION_FILE="$SCRIPT_DIR/VERSION"
CHANGELOG_FILE="$SCRIPT_DIR/CHANGELOG.md"

usage() {
    cat <<'EOF'
Usage: ./release.sh <patch|minor|major|X.Y.Z> [OPTIONS]
       ./release.sh --current
       ./release.sh --help

Commands:
  patch              Bump patch version (X.Y.Z -> X.Y.(Z+1))
  minor              Bump minor version (X.Y.Z -> X.(Y+1).0)
  major              Bump major version (X.Y.Z -> (X+1).0.0)
  X.Y.Z              Set an explicit SemVer version (e.g. 0.9.0 or 1.0.0)

Options:
  --current          Print current version from VERSION and exit
  --dry-run          Preview changes without modifying files or git state
  --no-commit        Update VERSION and CHANGELOG.md only (skip commit and tag)
  --no-tag           Update files and commit, but skip creating git tag
  --skip-tests       Skip pre-release syntax and regression tests
  --date YYYY-MM-DD  Override release date in CHANGELOG.md (default: today)
  --allow-dirty      Allow uncommitted changes (only with --dry-run or --no-commit)
  -h, --help         Show this help message
EOF
}

is_valid_semver() {
    [[ "$1" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
}

compare_semver() {
    local a_maj a_min a_pat b_maj b_min b_pat
    IFS=. read -r a_maj a_min a_pat <<< "$1"
    IFS=. read -r b_maj b_min b_pat <<< "$2"
    if [ "$a_maj" -ne "$b_maj" ]; then
        [ "$a_maj" -lt "$b_maj" ] && printf 'lt' || printf 'gt'
        return 0
    fi
    if [ "$a_min" -ne "$b_min" ]; then
        [ "$a_min" -lt "$b_min" ] && printf 'lt' || printf 'gt'
        return 0
    fi
    if [ "$a_pat" -ne "$b_pat" ]; then
        [ "$a_pat" -lt "$b_pat" ] && printf 'lt' || printf 'gt'
        return 0
    fi
    printf 'eq'
}

read_current_version() {
    local version=""
    if [ ! -f "$VERSION_FILE" ] || [ ! -r "$VERSION_FILE" ]; then
        log_error "VERSION file not found: $VERSION_FILE"
        return 1
    fi
    IFS= read -r version < "$VERSION_FILE" || true
    version="${version//[[:space:]]/}"
    if ! is_valid_semver "$version"; then
        log_error "Invalid SemVer in $VERSION_FILE: '$version'"
        return 1
    fi
    printf '%s' "$version"
}

BUMP_ARG=""
SHOW_CURRENT=false
DRY_RUN=false
NO_COMMIT=false
NO_TAG=false
SKIP_TESTS=false
ALLOW_DIRTY=false
RELEASE_DATE="$(date +%Y-%m-%d)"

while [ "$#" -gt 0 ]; do
    case "$1" in
        --current)
            SHOW_CURRENT=true
            shift
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        --no-commit)
            NO_COMMIT=true
            shift
            ;;
        --no-tag)
            NO_TAG=true
            shift
            ;;
        --skip-tests)
            SKIP_TESTS=true
            shift
            ;;
        --allow-dirty)
            ALLOW_DIRTY=true
            shift
            ;;
        --date)
            if [ "$#" -lt 2 ]; then
                log_error "--date requires a YYYY-MM-DD value."
                exit 1
            fi
            RELEASE_DATE="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            log_error "Unknown option: $1"
            usage >&2
            exit 1
            ;;
        *)
            if [ -n "$BUMP_ARG" ]; then
                log_error "Multiple version arguments provided: '$BUMP_ARG' and '$1'"
                usage >&2
                exit 1
            fi
            BUMP_ARG="$1"
            shift
            ;;
    esac
done

CURRENT_VERSION="$(read_current_version)"

if [ "$SHOW_CURRENT" = true ]; then
    if [ -n "$BUMP_ARG" ]; then
        log_error "--current cannot be combined with a version argument."
        exit 1
    fi
    echo "$CURRENT_VERSION"
    exit 0
fi

if [ -z "$BUMP_ARG" ]; then
    log_error "Missing version bump command (patch, minor, major, or X.Y.Z)."
    usage >&2
    exit 1
fi

if ! [[ "$RELEASE_DATE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
    log_error "Invalid --date value '$RELEASE_DATE' (expected YYYY-MM-DD)."
    exit 1
fi

if [ "$ALLOW_DIRTY" = true ] && [ "$DRY_RUN" = false ] && [ "$NO_COMMIT" = false ]; then
    log_error "--allow-dirty is only valid with --dry-run or --no-commit."
    exit 1
fi

IFS=. read -r CUR_MAJOR CUR_MINOR CUR_PATCH <<< "$CURRENT_VERSION"
case "$BUMP_ARG" in
    patch) NEW_VERSION="${CUR_MAJOR}.${CUR_MINOR}.$((CUR_PATCH + 1))" ;;
    minor) NEW_VERSION="${CUR_MAJOR}.$((CUR_MINOR + 1)).0" ;;
    major) NEW_VERSION="$((CUR_MAJOR + 1)).0.0" ;;
    *)
        if ! is_valid_semver "$BUMP_ARG"; then
            log_error "Invalid version '$BUMP_ARG'. Use patch, minor, major, or SemVer X.Y.Z (without leading 'v')."
            exit 1
        fi
        NEW_VERSION="$BUMP_ARG"
        ;;
esac

if [ "$(compare_semver "$NEW_VERSION" "$CURRENT_VERSION")" != "gt" ]; then
    log_error "Target version $NEW_VERSION must be greater than current version $CURRENT_VERSION."
    exit 1
fi

NEW_TAG="v${NEW_VERSION}"
PREV_TAG="v${CURRENT_VERSION}"

# Git checks
IN_GIT_REPO=false
if command -v git &>/dev/null && git -C "$SCRIPT_DIR" rev-parse --is-inside-work-tree &>/dev/null; then
    IN_GIT_REPO=true
fi

if [ "$NO_COMMIT" = false ] && [ "$IN_GIT_REPO" = false ]; then
    log_error "Not inside a Git repository: $SCRIPT_DIR (use --no-commit to update files only)."
    exit 1
fi

if [ "$IN_GIT_REPO" = true ]; then
    if git -C "$SCRIPT_DIR" rev-parse -q --verify "refs/tags/${NEW_TAG}" &>/dev/null; then
        log_error "Git tag ${NEW_TAG} already exists."
        exit 1
    fi

    if [ "$DRY_RUN" = false ] && [ "$ALLOW_DIRTY" = false ]; then
        if [ -n "$(git -C "$SCRIPT_DIR" status --porcelain)" ]; then
            log_error "Working tree is dirty. Commit or stash changes before releasing."
            exit 1
        fi
    fi
fi

# Validate CHANGELOG.md structure if present
HAS_CHANGELOG=false
if [ -f "$CHANGELOG_FILE" ]; then
    HAS_CHANGELOG=true
    if ! grep -qx '## \[Unreleased\]' "$CHANGELOG_FILE"; then
        log_error "CHANGELOG.md is missing an '## [Unreleased]' section."
        exit 1
    fi
    if grep -qE "^## \[${NEW_VERSION//./\\.}\]" "$CHANGELOG_FILE"; then
        log_error "CHANGELOG.md already contains an entry for ${NEW_VERSION}."
        exit 1
    fi
fi

# Dry run preview
if [ "$DRY_RUN" = true ]; then
    log_info "Dry run — no files or Git state will be modified."
    echo "  Current version: $CURRENT_VERSION ($PREV_TAG)"
    echo "  New version:     $NEW_VERSION ($NEW_TAG)"
    echo "  Release date:    $RELEASE_DATE"
    echo "  Actions:"
    echo "    - Update $VERSION_FILE -> $NEW_VERSION"
    if [ "$HAS_CHANGELOG" = true ]; then
        echo "    - Update $CHANGELOG_FILE -> add '## [$NEW_VERSION] - $RELEASE_DATE' and compare links"
    fi
    if [ "$NO_COMMIT" = false ]; then
        echo "    - Commit VERSION$([ "$HAS_CHANGELOG" = true ] && echo ' and CHANGELOG.md') with message 'chore(release): $NEW_TAG'"
        if [ "$NO_TAG" = false ]; then
            echo "    - Create annotated Git tag '$NEW_TAG' ('Release $NEW_TAG')"
        fi
    fi
    exit 0
fi

# Pre-release test gate
run_preflight_tests() {
    log_info "Running pre-release syntax and isolated regression checks..."
    local script test_script
    for script in "$SCRIPT_DIR/install.sh" "$SCRIPT_DIR/doctor.sh" "$SCRIPT_DIR/release.sh" "$SCRIPT_DIR/.bash_aliases" "$SCRIPT_DIR"/tests/*.sh; do
        [ -f "$script" ] || continue
        bash -n "$script"
    done
    for test_script in \
        "$SCRIPT_DIR/tests/test_versioning.sh" \
        "$SCRIPT_DIR/tests/test_doctor.sh" \
        "$SCRIPT_DIR/tests/test_installer.sh" \
        "$SCRIPT_DIR/tests/test_install_devtodo.sh" \
        "$SCRIPT_DIR/tests/test_bash_aliases.sh"
    do
        [ -f "$test_script" ] || continue
        bash "$test_script" > /dev/null
    done
    log_success "Pre-release checks passed."
}

if [ "$SKIP_TESTS" = false ]; then
    run_preflight_tests
fi

# Atomic update of VERSION
update_version_file() {
    local temp
    temp=$(mktemp "${VERSION_FILE}.tmp.XXXXXX")
    if ! printf '%s\n' "$NEW_VERSION" > "$temp"; then
        rm -f -- "$temp"
        return 1
    fi
    if ! mv -fT -- "$temp" "$VERSION_FILE"; then
        rm -f -- "$temp"
        return 1
    fi
}

# Atomic update of CHANGELOG.md
update_changelog_file() {
    local temp
    temp=$(mktemp "${CHANGELOG_FILE}.tmp.XXXXXX")
    if ! awk -v new_ver="$NEW_VERSION" -v prev_ver="$CURRENT_VERSION" -v rel_date="$RELEASE_DATE" '
        BEGIN {
            replaced_unreleased = 0
            replaced_link = 0
        }
        /^## \[Unreleased\]$/ && !replaced_unreleased {
            print "## [Unreleased]"
            print ""
            print "## [" new_ver "] - " rel_date
            replaced_unreleased = 1
            next
        }
        /^\[Unreleased\]: / && !replaced_link {
            line = $0
            sub(/^\[Unreleased\]:[[:space:]]+/, "", line)
            if (match(line, /\/compare\/[^[:space:]]+\.\.\.HEAD$/)) {
                base = substr(line, 1, RSTART - 1)
                print "[Unreleased]: " base "/compare/v" new_ver "...HEAD"
                print "[" new_ver "]: " base "/compare/v" prev_ver "...v" new_ver
            } else {
                print $0
            }
            replaced_link = 1
            next
        }
        { print }
    ' "$CHANGELOG_FILE" > "$temp"; then
        rm -f -- "$temp"
        return 1
    fi
    if ! mv -fT -- "$temp" "$CHANGELOG_FILE"; then
        rm -f -- "$temp"
        return 1
    fi
}

update_version_file
log_success "Updated VERSION: $CURRENT_VERSION -> $NEW_VERSION"

if [ "$HAS_CHANGELOG" = true ]; then
    update_changelog_file
    log_success "Updated CHANGELOG.md with [$NEW_VERSION] - $RELEASE_DATE"
fi

if [ "$NO_COMMIT" = true ]; then
    log_info "Skipped git commit and tag (--no-commit)."
    exit 0
fi

FILES_TO_ADD=("VERSION")
if [ "$HAS_CHANGELOG" = true ]; then
    FILES_TO_ADD+=("CHANGELOG.md")
fi

git -C "$SCRIPT_DIR" add -- "${FILES_TO_ADD[@]}"
git -C "$SCRIPT_DIR" commit -m "chore(release): ${NEW_TAG}"
log_success "Created release commit for ${NEW_TAG}"

if [ "$NO_TAG" = false ]; then
    git -C "$SCRIPT_DIR" tag -a "$NEW_TAG" -m "Release ${NEW_TAG}"
    log_success "Created annotated tag ${NEW_TAG}"
else
    log_info "Skipped git tag creation (--no-tag)."
fi

echo ""
log_info "Release ${BOLD}${NEW_TAG}${RESET} is ready locally. To publish:"
if [ "$NO_TAG" = false ]; then
    echo "  git push origin main --follow-tags"
else
    echo "  git push origin main"
fi
