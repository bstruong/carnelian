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
5. **Ranker fallback and local classify:** `DeterministicRanker` + sender training stay the fallback and a prior hint. `Carnelian::Eval::Classifier.predict` returns existing-label names, confidence, and `model_id`. High confidence writes existing labels only; low confidence goes to Needs review. Model down leaves mail pending. Enrichment stays async and must not block classify. One global threshold: `CARNELIAN_CONFIDENCE_THRESHOLD`, else account `auto_label_threshold`, else `0.85`.

## Reproduce: cloud vs homelab

| Verify | Cloud agent | Homelab (morning/evening) |
|---|---|---|
| Unit, lint, CI | Run the verification commands in this file | Same checks via GitHub Actions or configured self-hosted runners |
| Integration needing lab services | Explicitly enabled stubs, offline mode, or recorded synthetic fixtures | Operator runs real services from a handoff checklist |
| Cluster apply or secret sealing | Open a manifest PR only; never apply or seal | Operator or Grok Bot applies after review |
| GPU or local inference | Use an explicit stub or report the check as not run | Operator runs `<gpu-node>` / local server from a handoff |

Cloud agents cannot reach the homelab. Do not create tunnels or join a VPN. If verification needs the lab, write a short handoff in the PR with the repository, commands, required permissions, and pass/fail criteria, using placeholders and never secret values. Report lab-only checks as pending until the operator confirms them.

## Shared agent skills

Read only the matching skill on demand. New skills use `name`, `description`, `triggers`, and `lane` (`cloud`, `homelab`, `either`) frontmatter, followed by Purpose, Steps, Done when, No-gos, and Public-repo placeholders.

- [public-repo-leak-check](.cursor/skills/public-repo-leak-check/SKILL.md) — before committing, pushing, or opening a PR
- [stub-vs-real](.cursor/skills/stub-vs-real/SKILL.md) — when using or reviewing stubs and offline modes

Fill in `.github/pull_request_template.md` for each PR: one-sentence Intent, Given/When/Then scenarios mapped 1:1 to ordinary tests, and cloud versus homelab verification.
