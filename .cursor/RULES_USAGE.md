# Carnelian AI code review usage

High-signal review before merge. **Free tooling only** (no paid LLM APIs / Bugbot). Rule: `.cursor/rules/code-review.mdc`.

## Automated gates (GitHub Actions)

Non-draft PRs run **Shrek Review** (`.github/workflows/review.yml`):

1. `scripts/check-diff-size.sh` vs PR base — fail if churn >150 unless label `large-change-approved`.
2. `scripts/shrek_invariant_scan.py` — deterministic, no-network (no LLM).
3. Upsert sticky `<!-- carnelian-shrek-review -->` with `Verdict: APPROVED` or `Verdict: FLAGGED`.

Brakeman stays in `ci.yml`. Optional local LLM (e.g. Ollama) is fine for Composer help; not part of CI.

## Manual / Composer layer (five checklists)

After gates are green:

- `@git` (`main..HEAD`)
- `@code-review.mdc`
- One-sentence PR intent (inbox/sync/routing behavior)

The five checklists in the rule are this manual layer **on top of** the gates. Size ≤150 is a **hard** APPROVED condition (label override only).

## Sticky verdict

| Sticky line | Meaning |
|---|---|
| `**Verdict: APPROVED**` | Automated gates passed — still run Composer five-checks; merge when CI green |
| `**Verdict: FLAGGED**` | Fix size/invariant failures, push, re-run |

Merging agents: CI green + sticky **Verdict: APPROVED** + Composer five-checks clean. Do not send PRs to Brian. No paid review secrets.
