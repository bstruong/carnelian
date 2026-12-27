---
name: public-repo-leak-check
description: Check a change for private infrastructure details, secrets, and personal data before committing, pushing, or opening a PR.
triggers: [leak, public, placeholders, secrets, privacy]
lane: cloud
---

# Public-repo leak check

## Purpose
Keep private infrastructure, credentials, and personal data out of git and GitHub.

## Steps
1. Inspect `git diff origin/main...HEAD`, uncommitted and untracked changes, commit messages, PR text, and attachments.
2. Look for real hostnames, machine names, private or overlay-network IPs, local or tailnet DNS names, absolute lab mount paths, secrets, personal emails, and mailbox exports.
3. Search the diff for IP addresses, local DNS suffixes, absolute mount and home paths, email addresses, and token-like strings. Run `gitleaks detect --source . --redact -v` (add `--config .gitleaks.toml` if that file exists).
4. Replace findings with placeholders. If a secret was already pushed, stop and report its location without repeating its value.

## Done when
Changes and PR text contain only public information or placeholders, and leak checks pass.

## No-gos
- Never print secrets or commit a denylist of real private names. Use free tooling only.

## Public-repo placeholders
`<node-hostname>`, `<node-ip>`, `<lab-data-root>`, `<llm-endpoint>`, `user@example.com`, `192.0.2.x`.
