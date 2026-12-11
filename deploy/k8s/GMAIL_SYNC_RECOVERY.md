# Gmail sync recovery (homelab k3s)

Use when MCP `sync_status` reports **`configured: false`** / “No Gmail accounts
configured”, or `opportunities_search` stays empty while the real inbox has
recruiter mail.

**Lab fact:** Homelab `carnelian` PVC SQLite can be healthy with
**0** `email_accounts` / **0** `email_messages`. Solid Queue + `BatchSyncAndTriageJob`
still run on schedule and correctly **no-op**. That is not a queue bug — it is
missing OAuth-connected accounts on the PVC.

**Who runs re-auth:** The cluster operator must run
`bin/rails email:connect_account` **in-cluster** against the live PVC. Cloud
agents must **not** fake `EmailAccount` / `EmailMessage` rows and cannot complete
the Google browser consent flow from outside the private network.

Do **not** print or paste OAuth tokens, `RAILS_MASTER_KEY`, or `CARNELIAN_MCP_TOKEN`.
Secret `carnelian/carnelian-app` holds MCP token + master key only; Google OAuth
client id/secret live in Rails credentials unlocked by that master key.

## Root cause checklist (lab)

| Check | Command / expectation |
|-------|------------------------|
| Namespace / Deployment | `kubectl -n carnelian get deploy,po,pvc` → Deploy Ready, PVC **Bound**, `replicas: 1` |
| SQLite on PVC | Pod mounts `/rails/storage`; files `production.sqlite3` (+ queue/cache/cable) exist |
| No `DATABASE_URL` override | ConfigMap/Secret must **not** point SQLite elsewhere; `config/database.yml` uses `storage/*.sqlite3` |
| Solid Queue in Puma | ConfigMap `SOLID_QUEUE_IN_PUMA=true`; recurring `BatchSyncAndTriageJob` every 15m (`config/recurring.yml`) |
| Account rows | `kubectl -n carnelian exec deploy/carnelian -- bin/rails email:list_accounts` |
| OAuth material | Secret `carnelian/carnelian-app` has `RAILS_MASTER_KEY` (unlocks credentials + AR encryption). Refresh tokens live **encrypted in SQLite**, not as separate Secret keys. |
| Auth failures | After connect, if `last_sync_status=error` and message mentions `invalid_grant` / “Reconnect”, re-run connect (token revoked). |

Empty `email_accounts` after a fresh PVC / `db:prepare` is expected until OAuth
onboarding. Recurring sync then no-ops (and logs a warning) until at least one
**active** account exists.

## Re-auth / first connect

Replace `<mailbox@example.com>` with the real developer Gmail address locally
(do not commit personal addresses into the repo).

OAuth desktop flow listens on **`127.0.0.1:8085`** inside the pod. Port-forward
from an admin machine that can open a browser:

```bash
# Terminal A — forward OAuth callback + optional Rails UI
kubectl -n carnelian port-forward deploy/carnelian 8085:8085 3000:80

# Terminal B — interactive connect (do not log tokens)
kubectl -n carnelian exec -it deploy/carnelian -- bin/rails email:connect_account
```

1. Open the printed Google authorization URL while signed in as the target mailbox.
2. Approve Gmail scopes; browser hits `http://localhost:8085/oauth2callback`
   (via the port-forward).
3. Name the account (e.g. `Developer`) when prompted.
4. Confirm: `bin/rails email:list_accounts` shows the mailbox **ACTIVE**.

Google OAuth client id/secret come from Rails credentials
(`google.client_id` / `google.client_secret`) unlocked by `RAILS_MASTER_KEY`.
If those are missing in the image/credentials, the rake task will prompt — prefer
editing credentials offline and rebuilding the image rather than leaving secrets
in shell history.

## Kick sync + opportunities index

```bash
# Immediate sync (or wait ≤15m for BatchSyncAndTriageJob)
kubectl -n carnelian exec deploy/carnelian -- bin/rails runner \
  'acct = EmailAccount.active.find_by!(email: "<mailbox@example.com>"); acct.mark_sync_queued!; SyncAndTriageAccountJob.perform_now(acct.id, limit: 50)'

# Surface Job Opportunities from synced mail
kubectl -n carnelian exec deploy/carnelian -- bin/rails email:index_opportunities[all]
```

## Verify via MCP (read-only)

From a `tag:grokbot` node (bearer already configured in the client — do not rotate
or print `CARNELIAN_MCP_TOKEN`):

1. `sync_status` → `configured: true`, row for the connected mailbox with
   recent `last_synced_at`, `last_sync_status: "ok"`, and `message_count > 0`.
2. `opportunities_search` (year `2026` or `all`) → recruiter threads (human
   outreach, not job-board alert digests).

If sync stays `error` with “Reconnect the account”, repeat the connect flow
(step 1–3). Do **not** seed fake `EmailMessage` rows.
