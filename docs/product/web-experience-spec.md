# Carnelian web experience — product spec (1 of 2)

**Status:** Draft for Brian. Docs only; no application change ships with this file.
**Date:** 2026-12-29. **Audience:** Brian (product) and agents implementing later bets.

Carnelian is the self-hosted app Brian uses to read and organize Gmail. This
document states the target web experience. Part 2 (stacked PR) covers the data
model, metrics, Shape Up bets, and open questions.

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

Developer Done may remain a local queue action until a later bet extends
user-archive to every account. Personal Done / Archive already removes `INBOX`.

_Continued in the stacked PR: data model, success metrics, Shape Up bets, open questions._
