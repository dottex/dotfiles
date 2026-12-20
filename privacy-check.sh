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

# High-risk rules, shared by the file and history scans.
PRIVATE_KEY_RE='-----BEGIN([[:space:]][A-Z0-9_-]+)?[[:space:]]PRIVATE[[:space:]]KEY-----'
GITHUB_TOKEN_RE='gh[pousr]_[A-Za-z0-9_]{20,}|github_pat_[A-Za-z0-9_]{20,}'
CLOUD_KEY_RE='(AKIA|ASIA)[A-Z0-9]{16}'
URL_CREDENTIALS_RE='https?://[^[:space:]]+:[^[:space:]@]+@'
# Matched case-insensitively: file scans lowercase the line, history uses grep -i.
CREDENTIAL_RE='(password|passwd|secret|api[_-]?key|token)["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"']?[a-z0-9_./+=-]{12,}'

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

scan_line() {
    local path="$1" line_number="$2" line="$3"
    local email_re='(^|[^A-Za-z0-9._%+-])[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}([^A-Za-z0-9._%+-]|$)'
    local path_re='(^|[[:space:]="'"'"'`])(/home/[^[:space:]/]+|/Users/[^[:space:]/]+)'
    if [[ "$line" =~ $PRIVATE_KEY_RE ]]; then
        log_finding HIGH private-key "$path:$line_number" "private key material detected (value redacted)"
    elif [[ "$line" =~ $GITHUB_TOKEN_RE ]]; then
        log_finding HIGH github-token "$path:$line_number" "GitHub token-like value detected (value redacted)"
    elif [[ "$line" =~ $CLOUD_KEY_RE ]]; then
        log_finding HIGH cloud-access-key "$path:$line_number" "cloud access key detected (value redacted)"
    elif [[ "${line,,}" =~ $CREDENTIAL_RE ]]; then
        log_finding HIGH credential-assignment "$path:$line_number" "credential-like assignment detected (value redacted)"
    elif [[ "$line" =~ $URL_CREDENTIALS_RE ]]; then
        log_finding HIGH embedded-credentials "$path:$line_number" "URL contains embedded credentials (value redacted)"
    elif [[ "$line" =~ (^|[^0-9])((10|192\.168|172\.(1[6-9]|2[0-9]|3[0-1]))\.[0-9]{1,3}\.[0-9]{1,3})([^0-9]|$) ]]; then
        log_finding WARN private-network-address "$path:$line_number" "private network address detected (value redacted)"
    elif [[ "$line" =~ $email_re ]]; then
        if [[ "$line" != *"@users.noreply.github.com"* && "$line" != *"@example."* && "$line" != *"<"*">"* ]]; then
            log_finding WARN personal-email "$path:$line_number" "email address detected (value redacted)"
        fi
    elif [[ "$line" =~ $path_re ]]; then
        if [[ "$line" != *"/home/runner"* && "$line" != *"/home/ubuntu"* && "$line" != *"/home/vscode"* && "$line" != *"/home/codespace"* ]]; then
            log_finding WARN personal-path "$path:$line_number" "user-specific filesystem path detected (value redacted)"
        fi
    fi
}

scan_files() {
    local path line line_number
    while IFS= read -r -d '' path; do
        is_ignored "$path" && continue
        [ -f "$REPO_DIR/$path" ] || continue
        [ -r "$REPO_DIR/$path" ] || scanner_error "tracked file could not be read: $path"
        CHECKED_FILES=$((CHECKED_FILES + 1))
        line_number=0
        while IFS= read -r line || [ -n "$line" ]; do
            line_number=$((line_number + 1))
            scan_line "$path" "$line_number" "$line"
        done < "$REPO_DIR/$path"
    done < <(git -C "$REPO_DIR" ls-files -z)
    wait "$!" || scanner_error "tracked files could not be listed"
}

scan_history() {
    local history_file status
    if ! git -C "$REPO_DIR" rev-parse --verify HEAD >/dev/null 2>&1; then
        log_finding WARN history-unavailable "repository" "Git history is unavailable"
        return
    fi
    history_file="$(mktemp)" || scanner_error "temporary file could not be created"
    if ! git -C "$REPO_DIR" log --all --format='' --patch --binary >"$history_file" 2>/dev/null; then
        rm -f "$history_file"
        scanner_error "Git history could not be read"
    fi
    grep -E -q -e "$PRIVATE_KEY_RE" -e "$GITHUB_TOKEN_RE" -e "$CLOUD_KEY_RE" -e "$URL_CREDENTIALS_RE" "$history_file"
    status=$?
    if [ "$status" -eq 1 ]; then
        grep -E -i -q -e "$CREDENTIAL_RE" "$history_file"
        status=$?
    fi
    rm -f "$history_file"
    case "$status" in
        0) log_finding HIGH history-leak "Git history" "credential-like content exists in committed history (values redacted)" ;;
        1) ;;
        *) scanner_error "Git history could not be scanned" ;;
    esac
}

check_identity() {
    local email remote gh_identity gh_id gh_login canonical legacy
    email="$(git -C "$REPO_DIR" config --get user.email 2>/dev/null || true)"
    if [ -z "$email" ]; then
        log_finding WARN git-email "git config" "user.email is not configured"
    elif [[ "$email" != *@users.noreply.github.com ]]; then
        log_finding WARN github-anonymous-email "git config user.email" "commit email is not a GitHub anonymous noreply address (value redacted)"
    fi

    remote="$(git -C "$REPO_DIR" config --get remote.origin.url 2>/dev/null || true)"
    if [[ "$remote" =~ $URL_CREDENTIALS_RE ]]; then
        log_finding HIGH remote-credentials "git remote" "origin URL contains embedded credentials (value redacted)"
    fi

    if command -v gh >/dev/null 2>&1; then
        gh_identity="$(gh api user --jq '.id, .login' 2>/dev/null || true)"
        gh_id="$(printf '%s\n' "$gh_identity" | sed -n '1p')"
        gh_login="$(printf '%s\n' "$gh_identity" | sed -n '2p')"
        if [[ "$gh_id" =~ ^[0-9]+$ && "$gh_login" =~ ^[A-Za-z0-9-]+$ ]]; then
            canonical="${gh_id}+${gh_login}@users.noreply.github.com"
            legacy="${gh_login}@users.noreply.github.com"
            if [ -n "$email" ] && [ "$email" != "$canonical" ] && [ "$email" != "$legacy" ]; then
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

git -C "$REPO_DIR" rev-parse --git-dir >/dev/null 2>&1 ||
    scanner_error "not a readable Git repository: $REPO_DIR"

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

printf 'Privacy scan checked %d tracked file(s): %d high-risk finding(s), %d warning(s).\n' \
    "$CHECKED_FILES" "$HIGH_FINDINGS" "$WARNINGS"
[ "$HIGH_FINDINGS" -eq 0 ]
