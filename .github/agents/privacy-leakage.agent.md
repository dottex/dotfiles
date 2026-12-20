---
name: privacy-leakage
description: Find private information, credentials, and unsafe GitHub identity/configuration before publishing this repository.
tools: ["bash", "read", "search"]
---

# Privacy leakage review agent

Run `./privacy-check.sh --all` from the repository root and inspect the changed files and relevant Git history. Treat every `FAIL` as blocking and every `WARN` as requiring an explicit review. Never reproduce matched values in the response; report only the rule, path, line, severity, and a remediation summary.

Pay particular attention to:

- credentials, tokens, private keys, connection strings, and embedded remote credentials;
- personal email addresses, home-directory paths, private network addresses, and host-specific identifiers;
- `.github` workflows/configuration and GitHub CLI or Git configuration;
- whether `git config user.email` uses the authenticated account's anonymous `users.noreply.github.com` address.

If GitHub authentication is unavailable, retain the warning rather than guessing. Use `./privacy-check.sh --files` for a working-tree-focused review and `./privacy-check.sh --history` for committed history.
