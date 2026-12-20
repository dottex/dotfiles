#!/usr/bin/env bash
# Privacy and credential leakage checks for local use, CI, and pre-commit.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$SCRIPT_DIR"
MODE="all"
CONFIG_FILE="$REPO_DIR/.privacy-scanignore"
CONFIG_EXPLICIT=false
REPO_OVERRIDE=""
HIGH_FINDINGS=0
WARNINGS=0
CHECKED_FILES=0

# Match bytes, so invalid UTF-8 cannot hide a value from a rule.
export LC_ALL=C

# Rules shared by every scan. History is checked against HIGH_RULES only.
# credential-assignment is generic, so it runs last and yields to specific rules.
HIGH_RULES=(private-key github-token cloud-access-key embedded-credentials credential-assignment)
WARN_RULES=(private-network-address personal-email personal-path)
declare -A RULE_RE=(
    [private-key]='-----BEGIN([[:space:]][A-Z0-9_-]+)*[[:space:]]PRIVATE[[:space:]]KEY([[:space:]]BLOCK)?-----'
    [github-token]='gh[pousr]_[A-Za-z0-9_]{20,}|github_pat_[A-Za-z0-9_]{20,}'
    [cloud-access-key]='(AKIA|ASIA)[A-Z0-9]{16}'
    [embedded-credentials]='https?://[^[:space:]/@#?"'\'']+:[^[:space:]/@#?"'\'']+@'
    # Matched case-insensitively.
    [credential-assignment]='(password|passwd|secret|api[_-]?key|token)([_-]?(access[_-]?)?key)?["'\'']?[[:space:]]*[:=][[:space:]]*["'\'']?[a-z0-9_./+=-]{12,}'
    [private-network-address]='(^|[^0-9.])(10\.[0-9]{1,3}|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]{1,3}\.[0-9]{1,3}(\.?[^0-9.]|\.?$)'
    [personal-email]='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
    [personal-path]='(^|[[:space:]="'\''`:])/(home|Users)/[^][:space:]/"'\''`<>$:;,(){}|*]+'
)
declare -A RULE_MESSAGE=(
    [private-key]="private key material detected"
    [github-token]="GitHub token-like value detected"
    [cloud-access-key]="cloud access key detected"
    [embedded-credentials]="URL contains embedded credentials"
    [credential-assignment]="credential-like assignment detected"
    [private-network-address]="private network address detected"
    [personal-email]="email address detected"
    [personal-path]="user-specific filesystem path detected"
)
ALLOW_MARKER="privacy-check: allow"
declare -A HIGH_LOCATIONS=() ALLOWED_LOCATIONS=() REPORTED=()
WORK_DIR=""
trap '[ -z "$WORK_DIR" ] || rm -rf "$WORK_DIR"' EXIT

scanner_error() {
    printf 'ERROR: %s\n' "$1" >&2
    exit 2
}

usage() {
    cat <<'EOF'
Usage: ./privacy-check.sh [OPTIONS]

Checks tracked files, Git history, GitHub configuration, and commit identity.

Options:
  --files       Scan tracked repository files only
  --history     Scan Git history only
  --identity    Check Git/GitHub identity and remote configuration only
  --all         Run all checks (default)
  --repo DIR    Scan a different repository directory (for tests and wrappers)
  --config FILE Use an alternate ignore file
  -h, --help    Show this help

Suppressing reviewed false positives:
  Add "privacy-check: allow" to the line, or a path pattern to the ignore file.
  For committed history, the ignore file also accepts COMMIT:PATH as reported.

Exit status:
  0  No high-risk findings (warnings may still be reported)
  1  High-risk leakage found
  2  Invalid arguments or scanner error
EOF
}

log_finding() {
    local severity="$1" rule="$2" location="$3" message="$4"
    if [ "$severity" = "HIGH" ]; then
        HIGH_FINDINGS=$((HIGH_FINDINGS + 1))
        printf 'FAIL [%s] %s: %s\n' "$rule" "$location" "$message"
    else
        WARNINGS=$((WARNINGS + 1))
        printf 'WARN [%s] %s: %s\n' "$rule" "$location" "$message"
    fi
}

is_ignored() {
    local path="$1" pattern
    case "$path" in
        privacy-check.sh|.privacy-scanignore|tests/test_privacy_check.sh) return 0 ;;
    esac
    [ -f "$CONFIG_FILE" ] || return 1
    while IFS= read -r pattern || [ -n "$pattern" ]; do
        pattern="${pattern#"${pattern%%[![:space:]]*}"}"
        pattern="${pattern%"${pattern##*[![:space:]]}"}"
        [ -z "$pattern" ] || [[ "$pattern" == \#* ]] && continue
        [[ "$path" == $pattern ]] && return 0
    done < "$CONFIG_FILE"
    return 1
}

# True when a personal-email or personal-path match is a known non-personal value.
is_exempt_match() {
    local rule="$1" match="$2"
    case "$rule" in
        personal-email)
            case "${match,,}" in
                *@users.noreply.github.com|*@example.*|noreply@*|no-reply@*) return 0 ;;
            esac
            ;;
        personal-path)
            match="${match##*/}"
            case "${match%.}" in
                runner|ubuntu|vscode|codespace) return 0 ;;
            esac
            ;;
    esac
    return 1
}

# "text" is the whole line, or a single match for the personal-* rules.
report_match() {
    local severity="$1" rule="$2" location="$3" text="$4"
    is_exempt_match "$rule" "$text" && return 0
    [[ "$text" != *"$ALLOW_MARKER"* ]] || return 0
    [ -z "${ALLOWED_LOCATIONS[$location]:-}" ] || return 0
    # One finding per rule and line, however many matches the line has.
    [ -z "${REPORTED[$rule $location]:-}" ] || return 0
    if [ "$severity" = HIGH ]; then
        [ "$rule" != credential-assignment ] || [ -z "${HIGH_LOCATIONS[$location]:-}" ] || return 0
        HIGH_LOCATIONS[$location]=1
    fi
    REPORTED[$rule $location]=1
    log_finding "$severity" "$rule" "$location" "${RULE_MESSAGE[$rule]} (value redacted)"
}

# Write a rule's matches to $WORK_DIR/matches; extra arguments go to grep.
# Returns 1 when nothing matches.
find_matches() {
    local rule="$1" status
    shift
    case "$rule" in
        credential-assignment) set -- -i "$@" ;;
        # Exemptions apply per match, so list each match instead of its line.
        personal-*) set -- -o "$@" ;;
    esac
    grep -E -a -n -e "${RULE_RE[$rule]}" "$@" > "$WORK_DIR/matches"
    status=$?
    [ "$status" -le 1 ] || scanner_error "content could not be searched"
    return "$status"
}

scan_file_rule() {
    local severity="$1" rule="$2" start path match
    shift 2
    # Batches keep the argument list within system limits.
    for ((start = 1; start <= $#; start += 200)); do
        find_matches "$rule" -H --null -- "${@:start:200}" || continue
        while IFS= read -r -d '' path && IFS= read -r match; do
            report_match "$severity" "$rule" "${path#"$REPO_DIR/"}:${match%%:*}" "${match#*:}"
        done < "$WORK_DIR/matches"
    done
}

# Remember lines carrying the allow marker; personal-* matches do not include it.
load_allowed_locations() {
    local start path match status
    for ((start = 1; start <= $#; start += 200)); do
        grep -F -a -n -H --null -e "$ALLOW_MARKER" -- "${@:start:200}" > "$WORK_DIR/allowed"
        status=$?
        [ "$status" -le 1 ] || scanner_error "content could not be searched"
        while IFS= read -r -d '' path && IFS= read -r match; do
            ALLOWED_LOCATIONS[${path#"$REPO_DIR/"}:${match%%:*}]=1
        done < "$WORK_DIR/allowed"
    done
}

scan_files() {
    local path rule files=()
    while IFS= read -r -d '' path; do
        is_ignored "$path" && continue
        [ ! -L "$REPO_DIR/$path" ] || continue
        [ -f "$REPO_DIR/$path" ] || continue
        [ -r "$REPO_DIR/$path" ] || scanner_error "tracked file could not be read: $path"
        files+=("$REPO_DIR/$path")
    done < <(git -C "$REPO_DIR" ls-files -z)
    wait "$!" || scanner_error "tracked files could not be listed"
    CHECKED_FILES=${#files[@]}
    [ "$CHECKED_FILES" -gt 0 ] || return 0
    load_allowed_locations "${files[@]}"
    for rule in "${HIGH_RULES[@]}"; do scan_file_rule HIGH "$rule" "${files[@]}"; done
    for rule in "${WARN_RULES[@]}"; do scan_file_rule WARN "$rule" "${files[@]}"; done
}

# Split patches into added lines ("added") and their commit:path:line ("locations").
extract_added_lines() {
    git -C "$REPO_DIR" -c core.quotePath=false -c log.showRoot=true log --all \
        --format='commit %H' --no-show-signature --no-color --no-ext-diff --no-textconv \
        --no-renames --text -c -p -U0 --src-prefix=a/ --dst-prefix=b/ 2>/dev/null |
        tr -d '\000' |
        awk -v added="$WORK_DIR/added" -v locations="$WORK_DIR/locations" '
            /^commit / { commit = substr($2, 1, 12); in_hunk = 0; next }
            /^diff / { in_hunk = 0; next }
            /^@@/ {
                # Merge hunks have one @ and one prefix column per parent.
                match($0, /^@+/); columns = RLENGTH - 1
                match($0, /\+[0-9]+/); number = substr($0, RSTART + 1, RLENGTH - 1) + 0
                in_hunk = 1; next
            }
            !in_hunk && /^\+\+\+ / {
                path = substr($0, 5); sub(/\t$/, "", path)
                if (path ~ /^"/) path = substr(path, 2, length(path) - 2)
                path = substr(path, 3); next
            }
            in_hunk {
                prefix = substr($0, 1, columns)
                if (prefix ~ /^\++$/) {
                    print substr($0, columns + 1) > added
                    print commit ":" path ":" number > locations
                }
                if (prefix !~ /[-\\]/) number++
            }
        '
}

scan_history() {
    local rule match location source
    if ! git -C "$REPO_DIR" rev-parse --verify HEAD >/dev/null 2>&1; then
        log_finding WARN history-unavailable "repository" "Git history is unavailable"
        return
    fi
    # Missing commits would otherwise look like clean ones.
    if [ "$(git -C "$REPO_DIR" rev-parse --is-shallow-repository)" != false ]; then
        scanner_error "history is incomplete in a shallow clone; run 'git fetch --unshallow' first"
    fi
    : > "$WORK_DIR/added"
    : > "$WORK_DIR/locations"
    extract_added_lines || scanner_error "Git history could not be read"
    for rule in "${HIGH_RULES[@]}"; do
        find_matches "$rule" "$WORK_DIR/added" || continue
        awk -F: 'NR == FNR { wanted[$1]; next } FNR in wanted' \
            "$WORK_DIR/matches" "$WORK_DIR/locations" > "$WORK_DIR/match-locations" ||
            scanner_error "Git history could not be scanned"
        while IFS= read -r match <&3 && IFS= read -r location <&4; do
            source="${location%:*}"
            is_ignored "${source#*:}" && continue
            is_ignored "$source" && continue
            report_match HIGH "$rule" "$location" "${match#*:}"
        done 3< "$WORK_DIR/matches" 4< "$WORK_DIR/match-locations"
    done
}

# A plain username is harmless; a password or a token used as the username is not.
is_secret_userinfo() {
    local userinfo="$1"
    [[ "$userinfo" =~ :. ]] && return 0
    [[ "$userinfo" =~ ${RULE_RE[github-token]} ]] && return 0
    # Other hosts' tokens: long opaque values containing a digit.
    [ "${#userinfo}" -ge 20 ] && [[ "$userinfo" == *[0-9]* ]]
}

check_identity() {
    local email email_lower remote_key remote_url gh_identity gh_id gh_login canonical legacy
    local remote_userinfo_re='https?://([^[:space:]/@#?]+)@'
    email="$(git -C "$REPO_DIR" config --get user.email 2>/dev/null || true)"
    email_lower="${email,,}"
    if [ -z "$email" ]; then
        log_finding WARN git-email "git config" "user.email is not configured"
    elif [[ "$email_lower" != *@users.noreply.github.com ]]; then
        log_finding WARN github-anonymous-email "git config user.email" "commit email is not a GitHub anonymous noreply address (value redacted)"
    fi

    while IFS=' ' read -r remote_key remote_url; do
        [ -n "$remote_key" ] || continue
        if [[ "$remote_url" =~ $remote_userinfo_re ]] && is_secret_userinfo "${BASH_REMATCH[1]}"; then
            log_finding HIGH remote-credentials "git config $remote_key" "remote URL contains embedded credentials (value redacted)"
        fi
    done < <(git -C "$REPO_DIR" config --get-regexp '^remote\..*\.(url|pushurl)$' 2>/dev/null || true)

    if command -v gh >/dev/null 2>&1; then
        gh_identity="$(gh api user --jq '.id, .login' 2>/dev/null || true)"
        gh_id="$(printf '%s\n' "$gh_identity" | sed -n '1p')"
        gh_login="$(printf '%s\n' "$gh_identity" | sed -n '2p')"
        if [[ "$gh_id" =~ ^[0-9]+$ && "$gh_login" =~ ^[A-Za-z0-9-]+$ ]]; then
            canonical="${gh_id}+${gh_login}@users.noreply.github.com"
            legacy="${gh_login}@users.noreply.github.com"
            if [ -n "$email" ] && [ "$email_lower" != "${canonical,,}" ] && [ "$email_lower" != "${legacy,,}" ]; then
                log_finding WARN github-anonymous-email "git config user.email" "email does not match the authenticated GitHub account's anonymous address (value redacted)"
            fi
        else
            log_finding WARN github-auth-unverified "gh api user" "GitHub account identity could not be verified"
        fi
    else
        log_finding WARN github-auth-unverified "gh" "GitHub CLI is unavailable; anonymous email could not be verified"
    fi
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --files) MODE=files; shift ;;
        --history) MODE=history; shift ;;
        --identity) MODE=identity; shift ;;
        --all) MODE=all; shift ;;
        --repo)
            [ "$#" -ge 2 ] || { printf 'ERROR: --repo requires a directory.\n' >&2; exit 2; }
            REPO_OVERRIDE="$2"
            shift 2
            ;;
        --config)
            [ "$#" -ge 2 ] || { printf 'ERROR: --config requires a file.\n' >&2; exit 2; }
            CONFIG_FILE="$2"
            CONFIG_EXPLICIT=true
            shift 2
            ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'ERROR: unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
done

if [ -n "$REPO_OVERRIDE" ]; then
    REPO_DIR="$(cd "$REPO_OVERRIDE" 2>/dev/null && pwd)" || {
        printf 'ERROR: repository directory not found: %s\n' "$REPO_OVERRIDE" >&2
        exit 2
    }
    if [ "$CONFIG_EXPLICIT" = false ]; then
        CONFIG_FILE="$REPO_DIR/.privacy-scanignore"
    fi
fi

if [ "$CONFIG_EXPLICIT" = true ]; then
    [ -f "$CONFIG_FILE" ] && [ -r "$CONFIG_FILE" ] ||
        scanner_error "ignore file could not be read: $CONFIG_FILE"
fi

git -C "$REPO_DIR" rev-parse --git-dir >/dev/null 2>&1 ||
    scanner_error "not a readable Git repository: $REPO_DIR"

WORK_DIR="$(mktemp -d)" || scanner_error "temporary directory could not be created"

case "$MODE" in
    files) scan_files ;;
    history) scan_history ;;
    identity) check_identity ;;
    all)
        scan_files
        scan_history
        check_identity
        ;;
esac

case "$MODE" in
    files|all)
        printf 'Privacy scan checked %d tracked file(s): %d high-risk finding(s), %d warning(s).\n' \
            "$CHECKED_FILES" "$HIGH_FINDINGS" "$WARNINGS"
        ;;
    *)
        printf 'Privacy scan (%s): %d high-risk finding(s), %d warning(s).\n' \
            "$MODE" "$HIGH_FINDINGS" "$WARNINGS"
        ;;
esac
[ "$HIGH_FINDINGS" -eq 0 ]
