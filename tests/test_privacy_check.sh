#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SCANNER="$REPO_DIR/privacy-check.sh"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Commits below must not depend on the host having a Git identity.
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid

# Assemble fake secrets at runtime: --history scans this file's own commits,
# so no literal here may match a scanner rule.
fake_token="ghp_""123456789012345678901234567890"
fake_pat="github_pat_""11ABCDEFG0abcdefghijklmnop"
fake_key_header="-----BEGIN RSA ""PRIVATE KEY-----"
fake_pgp_key_header="-----BEGIN PGP ""PRIVATE KEY BLOCK-----"
fake_ssh2_key_header="-----BEGIN SSH2 ENCRYPTED ""PRIVATE KEY-----"
fake_cloud_id="AKIA""ABCDEFGHIJKLMNOP"
fake_value="abcdefghijklmnop"
fake_userinfo="user:password"
fake_url="https://${fake_userinfo}@example.invalid/repo.git"

assert_contains() {
    local haystack="$1" needle="$2"
    printf '%s' "$haystack" | grep -Fq "$needle"
}

assert_not_contains() {
    local haystack="$1" needle="$2"
    ! printf '%s' "$haystack" | grep -Fq "$needle"
}

assert_status() {
    local expected="$1"
    shift
    set +e
    "$@" >/dev/null 2>&1
    local actual=$?
    set -e
    [ "$actual" -eq "$expected" ]
}

clean_repo="$TMP_DIR/clean"
mkdir "$clean_repo"
git -C "$clean_repo" init -q
git -C "$clean_repo" config user.name Test
git -C "$clean_repo" config user.email "12345+test@example.invalid"
printf 'safe configuration\n' > "$clean_repo/config.txt"
git -C "$clean_repo" add config.txt
git -C "$clean_repo" commit -qm initial

clean_output="$(
    bash "$SCANNER" --repo "$clean_repo" --files
)"
assert_contains "$clean_output" "0 high-risk finding(s)"

leaky_repo="$TMP_DIR/leaky"
mkdir "$leaky_repo"
git -C "$leaky_repo" init -q
git -C "$leaky_repo" config user.name Test
git -C "$leaky_repo" config user.email "test@example.invalid"
printf 'token = %s\n' "$fake_token" > "$leaky_repo/config.txt"
git -C "$leaky_repo" add config.txt
git -C "$leaky_repo" commit -qm leak

set +e
leak_output="$(
    bash "$SCANNER" --repo "$leaky_repo" --files
)"
leak_status=$?
set -e
[ "$leak_status" -eq 1 ]
assert_contains "$leak_output" "github-token"
assert_contains "$leak_output" "value redacted"
assert_not_contains "$leak_output" "123456789012345678901234567890"

set +e
history_output="$(
    bash "$SCANNER" --repo "$leaky_repo" --history
)"
history_status=$?
set -e
[ "$history_status" -eq 1 ]
assert_contains "$history_output" "[github-token]"
assert_not_contains "$history_output" "123456789012345678901234567890"

identity_repo="$TMP_DIR/identity"
mkdir "$identity_repo"
git -C "$identity_repo" init -q
git -C "$identity_repo" config user.name Test
git -C "$identity_repo" config user.email "real@example.invalid"
printf 'safe\n' > "$identity_repo/config.txt"
git -C "$identity_repo" add config.txt
git -C "$identity_repo" commit -qm initial
set +e
identity_output="$(
    PATH="/usr/bin:/bin" bash "$SCANNER" --repo "$identity_repo" --identity
)"
identity_status=$?
set -e
[ "$identity_status" -eq 0 ]
assert_contains "$identity_output" "github-anonymous-email"
assert_contains "$identity_output" "github-auth-unverified"

gh_bin="$TMP_DIR/gh-bin"
mkdir "$gh_bin"
cat > "$gh_bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '42\ntestuser\n'
EOF
chmod +x "$gh_bin/gh"
authenticated_output="$(
    PATH="$gh_bin:/usr/bin:/bin" bash "$SCANNER" --repo "$identity_repo" --identity
)"
assert_contains "$authenticated_output" "github-anonymous-email"
assert_contains "$authenticated_output" "authenticated GitHub account"

git -C "$identity_repo" config user.email "42+testuser@users.noreply.github.com"
canonical_output="$(
    PATH="$gh_bin:/usr/bin:/bin" bash "$SCANNER" --repo "$identity_repo" --identity
)"
assert_not_contains "$canonical_output" "github-anonymous-email"

git -C "$identity_repo" config user.email "testuser@users.noreply.github.com"
legacy_output="$(
    PATH="$gh_bin:/usr/bin:/bin" bash "$SCANNER" --repo "$identity_repo" --identity
)"
assert_not_contains "$legacy_output" "github-anonymous-email"

# GitHub logins are case-preserving, while noreply emails are case-insensitive.
cat > "$gh_bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '42\nTestUser\n'
EOF
mixed_case_legacy_output="$(
    PATH="$gh_bin:/usr/bin:/bin" bash "$SCANNER" --repo "$identity_repo" --identity
)"
assert_not_contains "$mixed_case_legacy_output" "github-anonymous-email"

git -C "$identity_repo" config user.email "42+testuser@users.noreply.github.com"
mixed_case_canonical_output="$(
    PATH="$gh_bin:/usr/bin:/bin" bash "$SCANNER" --repo "$identity_repo" --identity
)"
assert_not_contains "$mixed_case_canonical_output" "github-anonymous-email"

cat > "$gh_bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'not-an-id\nnot a login\n'
EOF
malformed_auth_output="$(
    PATH="$gh_bin:/usr/bin:/bin" bash "$SCANNER" --repo "$identity_repo" --identity
)"
assert_contains "$malformed_auth_output" "github-auth-unverified"

no_email_repo="$TMP_DIR/no-email"
mkdir "$no_email_repo"
git -C "$no_email_repo" init -q
git -C "$no_email_repo" config user.email ""
no_email_output="$(
    PATH="$gh_bin:/usr/bin:/bin" bash "$SCANNER" --repo "$no_email_repo" --identity
)"
assert_contains "$no_email_output" "git-email"

remote_repo="$TMP_DIR/remote"
mkdir "$remote_repo"
git -C "$remote_repo" init -q
git -C "$remote_repo" remote add origin "$fake_url"
set +e
remote_output="$(
    bash "$SCANNER" --repo "$remote_repo" --identity
)"
remote_status=$?
set -e
[ "$remote_status" -eq 1 ]
assert_contains "$remote_output" "remote-credentials"
assert_contains "$remote_output" "remote.origin.url"
assert_not_contains "$remote_output" "password"

# Token-only HTTPS remotes, non-origin remotes, and pushurl are also caught.
token_remote_repo="$TMP_DIR/token-remote"
mkdir "$token_remote_repo"
git -C "$token_remote_repo" init -q
git -C "$token_remote_repo" remote add origin "https://example.invalid/org/repo.git"
git -C "$token_remote_repo" remote add sshremote "git@example.invalid:org/repo.git"
assert_status 0 bash "$SCANNER" --repo "$token_remote_repo" --identity
git -C "$token_remote_repo" remote add upstream "https://${fake_token}@example.invalid/org/repo.git"
set +e
token_remote_output="$(
    bash "$SCANNER" --repo "$token_remote_repo" --identity
)"
token_remote_status=$?
set -e
[ "$token_remote_status" -eq 1 ]
assert_contains "$token_remote_output" "remote-credentials"
assert_contains "$token_remote_output" "remote.upstream.url"
assert_not_contains "$token_remote_output" "123456789012345678901234567890"
git -C "$token_remote_repo" remote remove upstream
git -C "$token_remote_repo" remote set-url --push origin "https://${fake_token}@example.invalid/org/repo.git"
set +e
pushurl_output="$(
    bash "$SCANNER" --repo "$token_remote_repo" --identity
)"
pushurl_status=$?
set -e
[ "$pushurl_status" -eq 1 ]
assert_contains "$pushurl_output" "remote-credentials"
assert_contains "$pushurl_output" "remote.origin.pushurl"
assert_not_contains "$pushurl_output" "123456789012345678901234567890"

# A username alone is not a credential; a password or opaque token is.
userinfo_repo="$TMP_DIR/userinfo"
mkdir "$userinfo_repo"
git -C "$userinfo_repo" init -q
git -C "$userinfo_repo" remote add origin "https://example.invalid/org/repo.git"
for userinfo in alice alice: my-organisation-build-bot; do
    git -C "$userinfo_repo" remote set-url origin "https://${userinfo}@example.invalid/org/repo.git"
    assert_status 0 bash "$SCANNER" --repo "$userinfo_repo" --identity
done
for userinfo in "$fake_userinfo" ":$fake_value" "$fake_token" "glpat-""abc123def456ghi789jk"; do
    git -C "$userinfo_repo" remote set-url origin "https://${userinfo}@example.invalid/org/repo.git"
    assert_status 1 bash "$SCANNER" --repo "$userinfo_repo" --identity
done

rules_repo="$TMP_DIR/rules"
mkdir "$rules_repo"
git -C "$rules_repo" init -q
cat > "$rules_repo/findings.txt" <<EOF
private_key = $fake_key_header
cloud_key = $fake_cloud_id
secret = $fake_value
remote = $fake_url
email = alice@private.invalid
network = 10.20.30.40
path = /home/alice
EOF
git -C "$rules_repo" add findings.txt
git -C "$rules_repo" commit -qm findings
set +e
rules_output="$(
    bash "$SCANNER" --repo "$rules_repo" --files
)"
rules_status=$?
set -e
[ "$rules_status" -eq 1 ]
for rule in private-key cloud-access-key credential-assignment embedded-credentials personal-email private-network-address personal-path; do
    assert_contains "$rules_output" "$rule"
done
assert_not_contains "$rules_output" "ABCDEFGHIJKLMNOP"
assert_not_contains "$rules_output" "abcdefghijklmnop"
assert_not_contains "$rules_output" "alice@private.invalid"

safe_rules_repo="$TMP_DIR/safe-rules"
mkdir "$safe_rules_repo"
git -C "$safe_rules_repo" init -q
cat > "$safe_rules_repo/safe.txt" <<'EOF'
ci_home = /home/runner
github_email = bot@users.noreply.github.com
example_email = someone@example.invalid
scoped_pkg = https://localhost:3000/@scope/pkg
json_pair = {"url":"https://example.com:8080","email":"bot@users.noreply.github.com"}
query_email = https://example.com:8080?email=bot@users.noreply.github.com
EOF
git -C "$safe_rules_repo" add safe.txt
git -C "$safe_rules_repo" commit -qm safe
safe_rules_output="$(
    bash "$SCANNER" --repo "$safe_rules_repo" --files
)"
assert_contains "$safe_rules_output" "0 high-risk finding(s)"
assert_contains "$safe_rules_output" "0 warning(s)"
assert_status 0 bash "$SCANNER" --repo "$safe_rules_repo" --history

ignored_repo="$TMP_DIR/ignored"
mkdir "$ignored_repo"
git -C "$ignored_repo" init -q
cat > "$ignored_repo/.privacy-scanignore" <<'EOF'
fixture.txt
EOF
printf 'token = %s\n' "$fake_token" > "$ignored_repo/fixture.txt"
git -C "$ignored_repo" add .privacy-scanignore fixture.txt
git -C "$ignored_repo" commit -qm ignored
ignored_output="$(
    bash "$SCANNER" --repo "$ignored_repo" --files
)"
assert_contains "$ignored_output" "0 high-risk finding(s)"

custom_ignore="$TMP_DIR/custom-ignore"
printf 'fixture.txt\ncustom.txt\n' > "$custom_ignore"
printf 'token = %s\n' "$fake_token" > "$ignored_repo/custom.txt"
git -C "$ignored_repo" add custom.txt
git -C "$ignored_repo" commit -qm custom
custom_ignored_output="$(
    bash "$SCANNER" --repo "$ignored_repo" --config "$custom_ignore" --files
)"
assert_contains "$custom_ignored_output" "0 high-risk finding(s)"

untracked_repo="$TMP_DIR/untracked"
mkdir "$untracked_repo"
git -C "$untracked_repo" init -q
printf 'safe\n' > "$untracked_repo/tracked.txt"
printf 'token = %s\n' "$fake_token" > "$untracked_repo/untracked.txt"
git -C "$untracked_repo" add tracked.txt
git -C "$untracked_repo" commit -qm tracked
untracked_output="$(
    bash "$SCANNER" --repo "$untracked_repo" --files
)"
assert_contains "$untracked_output" "0 high-risk finding(s)"

empty_repo="$TMP_DIR/empty"
mkdir "$empty_repo"
git -C "$empty_repo" init -q
empty_history_output="$(
    bash "$SCANNER" --repo "$empty_repo" --history
)"
assert_contains "$empty_history_output" "history-unavailable"
assert_contains "$empty_history_output" "0 high-risk finding(s)"

# Each secret format must be caught on its own by both scans.
format_index=0
for secret_line in \
    "PASSWORD=$fake_value" \
    "Api_Key: $fake_value" \
    "\"password\": \"$fake_value\"" \
    "'token': '$fake_value'" \
    "AWS_SECRET_ACCESS_KEY=$fake_value" \
    "SECRET_KEY=$fake_value" \
    "secretKey: \"$fake_value\"" \
    "$fake_pat" \
    "$fake_pgp_key_header" \
    "$fake_ssh2_key_header"; do
    format_index=$((format_index + 1))
    format_repo="$TMP_DIR/format-$format_index"
    mkdir "$format_repo"
    git -C "$format_repo" init -q
    printf '%s\n' "$secret_line" > "$format_repo/config.txt"
    git -C "$format_repo" add config.txt
    git -C "$format_repo" commit -qm format
    assert_status 1 bash "$SCANNER" --repo "$format_repo" --files
    assert_status 1 bash "$SCANNER" --repo "$format_repo" --history
done

# Exemptions apply to each match, and one finding must not hide another.
lines_repo="$TMP_DIR/lines"
mkdir "$lines_repo"
git -C "$lines_repo" init -q
cat > "$lines_repo/lines.txt" <<EOF
alice@private.invalid and bot@users.noreply.github.com
bot@users.noreply.github.com and alice@private.invalid
Author: Alice <alice@private.invalid>
/home/runner and /home/alice
10.20.30.40 alice@private.invalid /home/alice
version 10.1.2 and build 10.1.2.3.4
bot@users.noreply.github.com <noreply@private.invalid> "/home/runner" /home/\$USER
connect to 192.168.1.10.
/home/runner2
token = $fake_token
EOF
git -C "$lines_repo" add lines.txt
git -C "$lines_repo" commit -qm lines
set +e
lines_output="$(bash "$SCANNER" --repo "$lines_repo" --files)"
set -e
lines_actual="$(printf '%s\n' "$lines_output" | sed -n 's/^[A-Z]* \[\(.*\)\] lines.txt:\([0-9]*\): .*/\2 \1/p' | sort -n)"
lines_expected="1 personal-email
2 personal-email
3 personal-email
4 personal-path
5 personal-email
5 personal-path
5 private-network-address
8 private-network-address
9 personal-path
10 github-token"
[ "$lines_actual" = "$lines_expected" ]

# The inline marker suppresses only its own line, in both scans.
marker_repo="$TMP_DIR/marker"
mkdir "$marker_repo"
git -C "$marker_repo" init -q
printf 'token = %s # privacy-check: allow\n' "$fake_value" > "$marker_repo/config.txt"
git -C "$marker_repo" add config.txt
git -C "$marker_repo" commit -qm marker
assert_status 0 bash "$SCANNER" --repo "$marker_repo" --files
assert_status 0 bash "$SCANNER" --repo "$marker_repo" --history
printf 'token = %s\n' "$fake_value" >> "$marker_repo/config.txt"
assert_status 1 bash "$SCANNER" --repo "$marker_repo" --files

# The marker also covers warnings, and one line gives one warning per rule.
printf '%s\n' \
    "alice@private.invalid /home/alice # privacy-check: allow" \
    "alice@private.invalid bob@private.invalid" > "$marker_repo/config.txt"
marker_output="$(bash "$SCANNER" --repo "$marker_repo" --files)"
assert_contains "$marker_output" "[personal-email] config.txt:2:"
assert_contains "$marker_output" "1 warning(s)"

# Many exempt matches on one long line must stay fast, with the last one caught.
long_repo="$TMP_DIR/long"
mkdir "$long_repo"
git -C "$long_repo" init -q
{
    seq -f 'bot%.0f@users.noreply.github.com' 20000 | tr '\n' ' '
    printf 'alice@private.invalid\n'
} > "$long_repo/long.txt"
git -C "$long_repo" add long.txt
long_output="$(timeout 30 bash "$SCANNER" --repo "$long_repo" --files)"
assert_contains "$long_output" "[personal-email] long.txt:1:"
assert_contains "$long_output" "1 warning(s)"

# History findings name commit, path and line, even after the secret is removed.
history_repo="$TMP_DIR/history"
mkdir "$history_repo"
git -C "$history_repo" init -q
# User settings must not change the parsed patch format.
git -C "$history_repo" config color.ui always
git -C "$history_repo" config diff.noprefix true
git -C "$history_repo" config log.showRoot false
printf 'one\ntwo\ntoken = %s\n' "$fake_token" > "$history_repo/a file.txt"
printf '*.txt -diff\n' > "$history_repo/.gitattributes"
git -C "$history_repo" add .
git -C "$history_repo" commit -qm leak
leak_commit="$(git -C "$history_repo" rev-parse HEAD | cut -c1-12)"
git -C "$history_repo" rm -q "a file.txt"
git -C "$history_repo" commit -qm remove
set +e
located_output="$(bash "$SCANNER" --repo "$history_repo" --history)"
located_status=$?
set -e
[ "$located_status" -eq 1 ]
assert_contains "$located_output" "[github-token] $leak_commit:a file.txt:3:"
assert_contains "$located_output" "1 high-risk finding(s)"
assert_not_contains "$located_output" "$fake_token"
for pattern in "a file.txt" "$leak_commit:a file.txt"; do
    printf '%s\n' "$pattern" > "$TMP_DIR/history-ignore"
    assert_status 0 bash "$SCANNER" --repo "$history_repo" --config "$TMP_DIR/history-ignore" --history
done
# A shallow clone hides older commits, so it must not pass as clean.
git clone -q --depth 1 "file://$history_repo" "$TMP_DIR/shallow"
assert_status 2 bash "$SCANNER" --repo "$TMP_DIR/shallow" --history
assert_status 2 bash "$SCANNER" --repo "$TMP_DIR/shallow" --all
assert_status 0 bash "$SCANNER" --repo "$TMP_DIR/shallow" --files
printf '000000000000:a file.txt\n' > "$TMP_DIR/history-ignore"
assert_status 1 bash "$SCANNER" --repo "$history_repo" --config "$TMP_DIR/history-ignore" --history

# A secret introduced only while resolving a merge is still found.
merge_repo="$TMP_DIR/merge"
mkdir "$merge_repo"
git -C "$merge_repo" init -q
printf 'base\n' > "$merge_repo/config.txt"
git -C "$merge_repo" add config.txt
git -C "$merge_repo" commit -qm base
merge_base="$(git -C "$merge_repo" symbolic-ref --short HEAD)"
git -C "$merge_repo" checkout -qb side
printf 'side\n' > "$merge_repo/config.txt"
git -C "$merge_repo" commit -qam side
git -C "$merge_repo" checkout -q "$merge_base"
printf 'main\n' > "$merge_repo/config.txt"
git -C "$merge_repo" commit -qam main
git -C "$merge_repo" merge -q side >/dev/null 2>&1 || true
printf 'merged\ntoken = %s\n' "$fake_token" > "$merge_repo/config.txt"
git -C "$merge_repo" commit -qam merge
merge_commit="$(git -C "$merge_repo" rev-parse HEAD | cut -c1-12)"
set +e
merge_output="$(bash "$SCANNER" --repo "$merge_repo" --history)"
set -e
assert_contains "$merge_output" "[github-token] $merge_commit:config.txt:2:"

# A conflicting merge keeping a parent's line must not re-attribute it to the merge.
merge_keep_repo="$TMP_DIR/merge-keep"
mkdir "$merge_keep_repo"
git -C "$merge_keep_repo" init -q
printf 'line1\nline2\nline3\n' > "$merge_keep_repo/config.txt"
git -C "$merge_keep_repo" add config.txt
git -C "$merge_keep_repo" commit -qm base
merge_keep_base="$(git -C "$merge_keep_repo" symbolic-ref --short HEAD)"
git -C "$merge_keep_repo" checkout -qb side
printf 'line1-side\nline2\nline3\n' > "$merge_keep_repo/config.txt"
git -C "$merge_keep_repo" commit -qam side
git -C "$merge_keep_repo" checkout -q "$merge_keep_base"
printf 'line1-main\ntoken = %s\nline3\n' "$fake_value" > "$merge_keep_repo/config.txt"
git -C "$merge_keep_repo" commit -qam main
parent_commit="$(git -C "$merge_keep_repo" rev-parse HEAD | cut -c1-12)"
git -C "$merge_keep_repo" merge -q side >/dev/null 2>&1 || true
printf 'line1-resolved\ntoken = %s\nline3\n' "$fake_value" > "$merge_keep_repo/config.txt"
git -C "$merge_keep_repo" commit -qam merge
printf '%s:config.txt\n' "$parent_commit" > "$merge_keep_repo/.privacy-scanignore"
assert_status 0 bash "$SCANNER" --repo "$merge_keep_repo" --history

# Tracked symlinks must not read external files or fail on unreadable targets.
symlink_repo="$TMP_DIR/symlink"
mkdir "$symlink_repo"
git -C "$symlink_repo" init -q
printf 'token = %s\n' "$fake_token" > "$TMP_DIR/external-secret.txt"
touch "$TMP_DIR/external-unreadable.txt"
chmod 000 "$TMP_DIR/external-unreadable.txt"
ln -s "$TMP_DIR/external-secret.txt" "$symlink_repo/secret-link.txt"
ln -s "$TMP_DIR/external-unreadable.txt" "$symlink_repo/unreadable-link.txt"
git -C "$symlink_repo" add secret-link.txt unreadable-link.txt
git -C "$symlink_repo" commit -qm symlinks
symlink_output="$(bash "$SCANNER" --repo "$symlink_repo" --files)"
chmod 600 "$TMP_DIR/external-unreadable.txt"
assert_contains "$symlink_output" "0 high-risk finding(s)"

# The scanner and this test must not trip the history scan once committed.
self_repo="$TMP_DIR/self"
mkdir "$self_repo"
git -C "$self_repo" init -q
cp "$SCANNER" "${BASH_SOURCE[0]}" "$self_repo/"
git -C "$self_repo" add .
git -C "$self_repo" commit -qm self
assert_status 0 bash "$SCANNER" --repo "$self_repo" --history

# pre-commit runs the script from its own clone with the consumer repo as cwd.
hook_repo="$TMP_DIR/hook"
mkdir "$hook_repo"
git -C "$hook_repo" init -q
cp "$SCANNER" "$hook_repo/privacy-check.sh"
hook_args="$(sed -n 's/^ *args: \[\(.*\)\]$/\1/p' "$REPO_DIR/.pre-commit-hooks.yaml")"
IFS=', ' read -r -a hook_argv <<< "$hook_args"
run_hook() (
    cd "$1"
    bash "$hook_repo/privacy-check.sh" "${hook_argv[@]}"
)
assert_status 1 run_hook "$leaky_repo"
assert_status 0 run_hook "$clean_repo"

# Scanner errors must never look like a clean result.
mkdir "$TMP_DIR/not-git"
for mode in --files --history --identity --all; do
    assert_status 2 bash "$SCANNER" --repo "$TMP_DIR/not-git" "$mode"
done
corrupt_repo="$TMP_DIR/corrupt"
cp -R "$clean_repo" "$corrupt_repo"
printf 'broken' > "$corrupt_repo/.git/index"
assert_status 2 bash "$SCANNER" --repo "$corrupt_repo" --files
rm -rf "$corrupt_repo/.git/objects"/??
assert_status 2 bash "$SCANNER" --repo "$corrupt_repo" --history

assert_status 0 bash "$SCANNER" --help
assert_status 2 bash "$SCANNER" --unknown-option
assert_status 2 bash "$SCANNER" --config
assert_status 2 bash "$SCANNER" --repo "$clean_repo" --config "$TMP_DIR/does-not-exist" --files
assert_status 2 bash "$SCANNER" --repo "$TMP_DIR/does-not-exist"

agent_file="$REPO_DIR/.github/agents/privacy-leakage.agent.md"
workflow_file="$REPO_DIR/.github/workflows/privacy.yml"
precommit_file="$REPO_DIR/.pre-commit-hooks.yaml"
for required_file in "$agent_file" "$workflow_file" "$precommit_file"; do
    [ -f "$required_file" ]
done
for required_text in \
    "privacy-check.sh --all" \
    "Never reproduce matched values" \
    "users.noreply.github.com"; do
    grep -Fq "$required_text" "$agent_file"
done
grep -Fq "privacy-check.sh --all" "$workflow_file"
grep -Fq "permissions:" "$workflow_file"
grep -Fq "privacy-check.sh" "$precommit_file"

printf 'privacy scanner tests passed\n'
