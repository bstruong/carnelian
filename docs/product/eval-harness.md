# Offline eval harness (B8)

Harness code lives in this repo. The golden set of emails with known-correct
labels lives only on the self-hosted deployment and is never committed.

## On-host mount

Mount a private directory from `<lab-data-root>` into the app container:

- Host: `<lab-data-root>/carnelian-eval`
- Container: `/eval`

Set:

| Variable | Placeholder value |
|----------|-------------------|
| `CARNELIAN_GOLDEN_SET_PATH` | `/eval/golden.jsonl` |
| `CARNELIAN_EVAL_REPORT_PATH` | `/eval/latest-report.json` |
| `CARNELIAN_EVAL_BASELINE_PATH` | `/eval/baseline.json` |
| `CARNELIAN_CONFIDENCE_THRESHOLD` | optional; default `0.85` (`auto_label_threshold`) |
| `CARNELIAN_EVAL_TOLERANCE` | optional; default `0.01` |

Each golden-set row is JSON with `id`, `account` (`Developer` or `Personal`),
`from`, `subject`, `labels` (known-correct Gmail label names), and optional
`snippet`, `body`, `headers`, `remote_labels`. Do not copy those files into git.

## Run

```bash
bin/rails carnelian:eval:run
CARNELIAN_EVAL_ACCEPT_BASELINE=true bin/rails carnelian:eval:gate   # first baseline only
bin/rails carnelian:eval:gate   # before any model, prompt, threshold, or rule change goes live
```

The gate prints per-label precision/recall, overall accuracy, and the
Needs-review rate. It exits non-zero if accuracy drops by more than the
tolerance. Cloud CI uses synthetic fixtures only; the real golden set is a
homelab operator step.

Eval classifies through `Carnelian::Eval::Predictor` (read-only). It calls
B2 `Carnelian::Eval::Classifier.predict` when that class is present; otherwise
it uses `DeterministicRanker`. Needs-review uses B2
`Carnelian::ConfidenceThreshold` when present, otherwise the account default
`auto_label_threshold`. No Gmail writes.

## Accuracy stats screen

B3 owns the stats UI. Until that screen exists, read
`Carnelian::Eval::StatsSnapshot.latest` for the last report (`accuracy`,
`needs_review_rate`, `per_label`). The snapshot omits message bodies.
