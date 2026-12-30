# Carnelian web experience — product spec

**Status:** Product spec. This slice implements the 60 s History poll and matching classify backfill.
**Date:** 2026-12-29. **Audience:** Brian (product) and agents implementing later bets.

Carnelian is the self-hosted app Brian uses to read and organize Gmail. This
document states the target web experience: local-model labeling, review gating,
corrections, recommendations, a unified inbox, and Gmail write safety.

**Privacy in this file:** account labels are **Developer** and **Personal**. No
mailbox addresses, contact names, or hostnames. Inference is described as a
**local GPU server in Brian's homelab** on a **private network**.

## Problem

Native Gmail on web and mobile is too cumbersome for daily inbox work. Brian
switches accounts, hunts for mail that still needs a decision, and repeats
filing that the product should already know. Carnelian today syncs connected
Gmail accounts and can apply existing labels, with Developer and Personal as
separate daily surfaces. Home already has an all-accounts entry, but the
product is not yet one fast session across every inbox, and organization is
still too manual.

The 2026-12-29 product goal: **one web app where Brian manages all of his
Gmail inboxes.** A later mobile app wraps the same pages. Web ships first.

## Goals

1. **Auto-organize.** A model running on a local GPU server in Brian's homelab
   classifies every new email into that account's **existing** Gmail labels
   with high accuracy, so Brian does not organize by hand. Email content is
   never sent to a cloud LLM.
2. **Confidence gating.** Low-confidence mail goes to a short **Needs review**
   list. Carnelian does not guess a label when it is unsure.
3. **Learn from corrections.** When Brian moves or relabels mail in Carnelian,
   that action is stored as a correction. Future classification uses few-shot
   retrieval of similar past corrections plus learned per-sender rules.
   Accuracy improves with use. There is no separate retraining step. The UI
   shows accuracy and correction stats.
4. **Recommendations.** Carnelian analyzes mail and suggests organization
   changes: create a label, merge labels, or route a sender to a different
   existing label. Brian approves each suggestion before it is applied.
5. **Unified session.** One view across all connected Gmail accounts, plus
   per-account filtering. Today that is Developer and Personal.
6. **Phone-ready web.** Responsive layout and an installable PWA. Pages are
   laid out so Hotwire Native can wrap them later (Android first; minimum
   Android 9 / API 28). iOS native is deferred (needs a paid Apple account).

## Non-goals

- Replacing Gmail as the mail store. Gmail remains the source of truth.
- Cloud LLM APIs for classification, summaries, or recommendations.
- Silent label rename, merge, or delete.
- Auto-archiving anything that is not confident noise.
- A native iOS app in this product generation.
- Multi-user or shared-inbox use.
- Compose, send, and calendar as part of this web-experience generation.
- Shipping a native mobile app in the web-first bets.

## User flows

### Daily inbox session

1. Brian opens Carnelian in a browser or the installed PWA on the private
   network.
2. The default list is **all connected inboxes**, newest first. Each row shows
   which account the message belongs to (Developer or Personal today).
3. He filters to one account without changing the page layout.
4. Each row shows sender, subject, snippet, applied labels, and whether the
   item is in Needs review.
5. High-confidence mail is already labeled with that account's existing Gmail
   labels. Confident noise may already be archived (safety rule S1).
6. All other labeled mail stays in Inbox until Brian uses Done or Archive.
7. He clears Needs review, then works remaining Inbox mail. Done / Archive on
   click removes `INBOX` in Gmail and keeps the other labels.

### Correcting a mistake

1. Brian opens a message whose labels are wrong.
2. He picks the correct existing label or labels, or otherwise moves the
   message to the right destination in Carnelian.
3. Carnelian writes the Gmail change and stores a **correction** (account,
   message identity, labels before, labels after, timestamp).
4. When the correction is stable for that sender, Carnelian updates or creates
   a **sender rule** on that account.
5. Later similar mail retrieves this correction as few-shot context. There is
   no retrain control. Accuracy and correction counts update on screen.

### Approving a recommendation

1. Carnelian surfaces a recommendation: create a label, merge two labels, or
   route a sender to a different existing label.
2. The card shows evidence (counts and example subjects; the list does not
   expand full bodies) and the exact Gmail change that would run.
3. **Approve** applies only that change. **Dismiss** records a decline so the
   same idea is not repeated.
4. A new Gmail label is created only after Approve. Carnelian never renames or
   deletes labels on its own. A merge moves messages after approval. Deleting
   the source label, if ever, requires a separate explicit approval.

### Needs review list

1. New mail below the confidence threshold lands on **Needs review** instead
   of receiving a guessed label.
2. The list is short and filterable by account. Each item shows candidate
   label(s) and the confidence score.
3. Brian confirms the candidate, picks a different existing label, or leaves
   the message unlabeled in Inbox.
4. Confirming or changing the label stores a correction and removes the item
   from Needs review.

### Accuracy answer key

This slice measures shadow-mode agreement before Phase 2 hand-off. It does
not write Gmail labels.

1. `bin/rails carnelian:eval:sample` draws about 100 recent emails per
   account, stratified across categories and existing labels, runs the
   `gemma4-12b` classifier in dry-run, and stores predictions.
2. Brian opens **Accuracy** at `/accuracy`. Each row shows the predicted
   label and the current answer. The primary button saves that answer:
   **Correct ✓** when it matches the prediction, or **Save as** the picked
   label after a change. Keyboard: `j`/`k` move, `c` saves the current
   answer, `l` focuses the picker.
3. Each save is stored as a deletable **correction**. **Undo** returns that
   sample to the review list.
4. Those corrections are the golden set. `carnelian:eval:run` and
   `carnelian:eval:gate` read them from the database. No
   `CARNELIAN_GOLDEN_SET_PATH` is required.
5. The same page shows per-account agreement and progress toward the
   hand-off bar: 95% agreement over at least 200 emails and 2 weeks per
   account.

## Safety rules

These are product invariants. Implementation fails closed.

| Id | Rule |
|----|------|
| S1 | Auto-archive **only** noise (digests, receipts, alerts) when the classifier is confident. All other mail is labeled and stays in Inbox. |
| S2 | Create a new Gmail label **only** after Brian approves that recommendation. Never rename or delete labels automatically. |
| S3 | Done / Archive on Brian's click removes `INBOX` in Gmail. Already shipped for Personal. Sync, classify, and recommend never archive except S1. |
| S4 | Never remove `Keep`, `Keep/*`, or system labels automatically. |
| S5 | Classify only into labels that already exist on that account, until a create-label recommendation is approved. |
| S6 | Email content is processed only on a local GPU server in Brian's homelab. No cloud LLM. |
| S7 | A Gmail write that is not explicitly allowed is refused. Logs omit message bodies. |
| S8 | Filter-owned and protected label trees stay as Brian set them in Gmail unless he changes them there. |

Noise for S1 is mail whose existing label or high-confidence class is a digest,
receipt, or alert. People mail, security mail, and unlabeled mail stay in
Inbox.

Developer and Personal Done / Archive both remove `INBOX` in Gmail on the
user's click only. Personal already ships that write.

## Data model additions

These records are product additions. Exact columns land in later bets via Rails
generators. Existing tables that stay in use: `email_accounts`, `email_messages`,
`triage_records`, `sender_rules`, `gmail_labels`.

### Confidence

Each classification of a message stores a score used by Needs review.

| Field | Purpose |
|-------|---------|
| `confidence` | 0–1 score from the local classifier (`triage_records` already has a float; the product meaning becomes the review gate) |
| `confidence_band` | `high` or `review`; `review` when below the threshold |
| `classifier_labels` | Predicted existing Gmail label name or names for that account |
| `classified_at` / `model_id` | When and which local model produced the score |
| `noise_archive` | True only when safety rule S1 applied |

### Corrections

Stored when Brian relabels, moves, confirms, or overrides a label in Carnelian.

| Field | Purpose |
|-------|---------|
| `email_account_id` | Account scope; labels are per account |
| `email_message_id` | The message Brian corrected |
| `from_labels` / `to_labels` | Labels before and after the correction |
| `source` | `relabel`, `review_confirm`, or `review_override` |
| `created_at` | When Brian acted |

Corrections drive few-shot retrieval of similar past corrections. They stay
on-host, are kept indefinitely, and each one is deletable. Retrieval uses
sender, subject, and snippet only, never the full body. Bodies are not copied
into the correction row.

### Sender rules

Keep per-account `sender_rules`. Extend meaning:

- `source` already includes `manual` and `correction`; corrections continue to
  write rules.
- Target is an existing Gmail label on that account.
- A `noise` flag may allow S1 auto-archive when the classifier is confident.
- Provenance points at the correction that last taught the rule.

Email-address rules beat domain rules. Manual rules beat learned rules.

### Recommendations

| Field | Purpose |
|-------|---------|
| `kind` | `create_label`, `merge_labels`, or `reroute_sender` |
| `email_account_id` | Account the change belongs to |
| `payload` | Proposed names, sender, and destination label |
| `evidence` | Counts and example message ids, not bodies |
| `status` | `pending`, `approved`, or `dismissed` |
| `decided_at` | When Brian approved or dismissed |

Approve is the only path that may create a Gmail label.

## Success metrics

Measure on dogfood with Developer and Personal. Metric exports omit message
contents.

| Metric | Target after a learning period |
|--------|--------------------------------|
| Classification accuracy versus Brian's later corrections | ≥ 90% on high-confidence mail |
| Share of new mail that lands in Needs review | ≤ 15% |
| Share of high-confidence mail later corrected | ≤ 5% |
| Minutes per day in inbox (Carnelian session time) | Trend down versus a Gmail baseline |
| Auto-archive of non-noise mail | 0 |
| Unapproved label create, rename, or delete | 0 |
| `Keep` / `Keep/*` or system-label removals | 0 |
| Recommendation approve versus dismiss | Track; do not optimize for volume |

Capture baseline minutes per day in the first week before auto-organize ships.

## Phased rollout (Shape Up bets)

Each bet is independently reviewable. Web first. No bet is deployed from a
cloud agent.

| Bet | Appetite | Scope |
|-----|----------|-------|
| B1 Unified inbox | small | All-accounts view plus per-account filter; same row actions; responsive layout pass |
| B2 Local classify and confidence | medium | Local model picks existing labels; score stored; low confidence goes to Needs review; no cloud LLM |
| B3 Corrections and stats | medium | Relabel or move stores a correction; few-shot retrieval plus sender rules; accuracy and correction stats on screen |
| B4 Noise archive | small | Safety rule S1 only; tests that people and security mail stay in Inbox |
| B5 Recommendations | medium | Suggest create, merge, or reroute; apply only after Approve |
| B6 PWA polish | small | Installable, usable touch targets, last synced list available as a PWA shell |
| B7 Hotwire Native Android | later | Wrap the same pages; minimum Android 9 / API 28. iOS deferred |
| B8 Eval harness | medium | Offline harness in-repo; golden set stays on the self-hosted deployment; gate model, prompt, threshold, and rule changes |

B1 can ship on current routing. B2 through B5 change how mail is organized and
wait for B1's session shape. B7 waits until web daily-drive is stable. B8
should land before Phase 2 hand-off so live labeling is gated by evals.

### Safe retriage of existing mail

Existing triage rows already marked classified are not picked up by pending
backfill. A later operator slice reclassifies them without treating a rerun of
the current triage path as safe.

- Scope is one account, optional date range or limit, INBOX-only by default,
  and processed in batches.
- **Dry-run** stores predictions only and writes nothing to Gmail.
- **Apply** moves labels: remove labels Carnelian previously applied for that
  category, then add the new existing label. It never creates labels, never
  archives, suppresses notifications, skips user-corrected records, does not
  inflate sender stats, and keeps provenance.
- Low-confidence mail goes to Needs review without stripping labels.
- Per-message errors stay retryable. There is no silent ranker fallback.
- Each run reports summary counts.

Sibling slices for an answer key and a 60-second poll may edit this file later.
This section covers retriage only.

## Sync with Gmail and transition plan

Brian approved this section on 2026-12-29.

### Gmail is the source of truth

Carnelian mirrors Gmail. It does not own mailbox state.

- Incremental sync uses the Gmail History API. Each account stores `historyId`.
  Carnelian polls `history.list` every 60 s per account. If that `historyId`
  is expired, it falls back to a full resync. Solid Queue runs that History
  poll every 60 seconds. Classify backfill uses the same 60-second cadence,
  also runs after each account sync, and drains remaining pending rows so
  classify work keeps up when the local model returns.
- Pub/Sub is deferred because 60 s polling is enough. A later optional bet may
  add `users.watch` plus a Google Cloud Pub/Sub **PULL** subscription. PULL
  needs no public inbound endpoint and stays on the free tier only.
- Sync covers labels, INBOX / archive, read state, and deletes, whatever their
  source (Carnelian, the Gmail UI, filters, or another agent).

### Conflict rule

Gmail's current state wins. Carnelian re-applies a label only when the user
made that decision inside Carnelian.

### Change attribution

- Changes the user makes **inside Carnelian** are training signal (corrections).
- Changes from **outside** Carnelian — other agents such as Gemini or Grok Bot,
  the Gmail UI, and Gmail filters — are logged separately as **external
  changes**. They are **not** treated as corrections unless the user confirms
  them in Carnelian.

A later bet may add an `external_changes` record: account, message, labels
before and after, source (`gmail_ui`, `gmail_filter`, `agent`), and nullable
`confirmed_at`. Logs omit message bodies.

### Transition plan

**Phase 1 — shadow mode.** Existing tools keep managing the inbox. Carnelian
predicts labels only and measures agreement against what actually happens.
That produces a real accuracy number. This phase does not write labels and
does not auto-archive noise.

**Phase 2 — hand-off.** When shadow-mode agreement reaches 95% over at least
2 weeks and at least 200 emails per account, Carnelian takes over labeling and
noise auto-archive (S1). Other agents switch
to acting through Carnelian's MCP server instead of writing Gmail directly, so
their actions are attributed and recorded.

**Phase 3 — Carnelian primary.** Other agents become clients of Carnelian.
Existing Gmail filters and agent-side sender rules (for example, treating
certain job-board emails as noise) migrate into Carnelian sender rules and are
retired.

## Decisions (2026-12-29)

Brian answered the previous open questions.

1. **Model.** Gemma 4 on llama.cpp, using the largest Gemma 4 size and
   quantization that fits a 12 GB GPU with headroom for few-shot context.
   Inference runs on the GPU server.
2. **Latency.** Background sync may take up to about 10 s per email.
   Interactive relabel must finish under 1 s with no model call. Corrections
   are stored as training examples.
3. **Confidence.** One global threshold to start, then auto-tuned per label
   from corrections.
4. **Developer Done / Archive.** On the user's click only, remove `INBOX` in
   Gmail, the same as Personal.
5. **Label merge.** After approval, a merge only moves messages. Deleting the
   empty source label is a separate suggestion the user approves.
6. **Corrections.** Kept indefinitely. Each correction is deletable. Retrieval
   uses sender, subject, and snippet only, never the full body.
7. **Model down.** New mail stays in the Inbox marked pending and is
   backfilled when the model returns. Learned sender rules and the
   deterministic ranker still apply.
8. **Ranker.** The deterministic ranker stays as both the fallback and a prior
   hint to the model.
9. **Poll interval.** Gmail History API is polled every 60 s per account.
10. **Phase 2 hand-off.** 95% agreement over at least 2 weeks and at least
    200 emails per account.
11. **Pub/Sub.** Deferred because 60 s polling is enough. A Pub/Sub PULL
    subscription is a later optional bet.

## Evals

- A golden set of emails with known-correct labels is built from user
  corrections and the accuracy answer-key review. It lives in the
  self-hosted database and is never committed to the repo.
  `carnelian:eval:run` and `carnelian:eval:gate` read that set without an
  env-path setup. An optional on-host file path remains for synthetic CI
  fixtures.
- An offline eval harness, whose code lives in the repo, runs against the
  golden set before any model, prompt, threshold, or rule change goes live.
  It reports per-label precision and recall, overall accuracy, and the
  Needs-review rate, and blocks the change if accuracy regresses beyond a set
  tolerance.
- Eval results feed the accuracy stats screen.

