# Offline eval harness (B8)

Harness code lives in this repo. The golden set of emails with known-correct
labels lives only on the self-hosted deployment and is never committed.

## Golden set

The default golden set is the latest correction per message in the app
database. Build it with `carnelian:eval:sample` and `/accuracy`. Do not
commit mailbox rows.

An optional file path still works for synthetic fixtures:

| Variable | Placeholder value |
|----------|-------------------|
| `CARNELIAN_GOLDEN_SET_PATH` | unset (database) or a private jsonl path |
| `CARNELIAN_EVAL_REPORT_PATH` | optional; default `tmp/carnelian-eval/latest-report.json` |
| `CARNELIAN_EVAL_BASELINE_PATH` | optional; default `tmp/carnelian-eval/baseline.json` |
| `CARNELIAN_CONFIDENCE_THRESHOLD` | optional; default `0.85` (`auto_label_threshold`) |
| `CARNELIAN_EVAL_TOLERANCE` | optional; default `0.01` |

A file row is JSON with `id`, `account` (`Developer` or `Personal`),
`from`, `subject`, `labels` (known-correct Gmail label names), and optional
`snippet`, `body`, `headers`, `remote_labels`.

## Run

```bash
bin/rails carnelian:eval:sample              # ~100 recent emails per account, dry-run 12B
bin/rails "carnelian:eval:sample[100,Personal]"
bin/rails carnelian:eval:run                 # scores DB corrections by default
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

## Accuracy review

`/accuracy` lists unreviewed samples. The save button follows the picker:
keeping the prediction stores a confirmation, picking another label stores
an override. Last saved answers can be undone. The page also shows
per-account agreement plus progress toward 95% over 200 emails and 2 weeks.
Review is dry-run: it does not write Gmail.

`Carnelian::Eval::StatsSnapshot.latest` still reads the last harness report.
The snapshot omits message bodies.
