# Carnelian — Agent & Repository Conventions

Self-hosted Rails 8 Gmail sync and local-LLM triage application.

## Verification Commands
- **Tests (offline):** `CARNELIAN_OFFLINE_MODE=true bin/rails test`
- **System tests:** `CARNELIAN_OFFLINE_MODE=true bin/rails test:system`
- **PR review:** Free Shrek gates (`.github/workflows/review.yml`: ≤150 LOC + invariant scan + sticky) plus Composer five-checks via `.cursor/rules/code-review.mdc` (see `.cursor/RULES_USAGE.md`). No paid APIs. Merge when CI green and sticky `Verdict: APPROVED`. Do not send PRs to Brian.

## Core Invariants
1. **Offline Test Determinism:** Automated tests must never make live HTTP calls to Gmail APIs, Nextcloud WebDAV, or inference. Always run with `CARNELIAN_OFFLINE_MODE=true` or deterministic stubs/mocks.
2. **Credential & PII Safety:**
   - Never commit `config/master.key`, raw OAuth tokens, personal emails, or real mailbox exports.
   - Export CSVs belong under `tmp/carnelian-artifacts/` (gitignored) or outside the repo.
3. **Inference Endpoint:**
   - Default LLM inference is `http://127.0.0.1:8080/v1`, overridable via `CARNELIAN_INFERENCE_URL` or `OPENAI_BASE_URL`.
   - Do not hardcode private LAN hostnames or IPs in tracked code.
4. **Schema via Generators:** Never create `db/migrate/*.rb` with the editor as the first step. All new migrations must be created with `bin/rails generate migration` or `bin/rails g model` (or related Rails generators). After generation, only edit the stub for nulls, defaults, and indexes. Do not invent migration version timestamps by hand.
5. **Deterministic routing first:** Inbox destination is decided by `DeterministicRanker` + sender training. Local LLMs only enrich summaries/risks asynchronously and must not block routing.
