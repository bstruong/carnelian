# Carnelian

Self-hosted multi-account Gmail command center on **Rails 8**.

Carnelian syncs Gmail accounts, routes mail with a **deterministic ranker + sender training**, optionally enriches summaries via a local OpenAI-compatible LLM, and presents an action-first UI: **Home**, **Today**, **Process**, and collections (Briefing / Receipts / Shipping / Applications). Low-value mail stays out of the main experience under Ignore.

## How it works

1. **Sync** pulls Gmail messages (incremental history when possible).
2. **`DeterministicRanker`** chooses Focus / Hold / Briefing / Suspect / Mute before any LLM call.
3. **`RoutingService`** applies Gmail labels only — never removes `INBOX` or `UNREAD`.
4. **`EnrichTriageJob`** (optional) asks your local inference endpoint for summary / risks / action items only—it never changes destination.
5. You teach Carnelian from **Process** and **Trainings** (sender rules override heuristics).

## Stack

| Component | Technology |
| :--- | :--- |
| Runtime | Ruby / Rails 8.1 |
| Background jobs | Solid Queue (15m sync, daily digest) |
| Inference | OpenAI-compatible HTTP API (`CARNELIAN_INFERENCE_URL` / `OPENAI_BASE_URL`) |
| Document export | WebDAV client (Nextcloud-compatible) |
| Secrets at rest | Active Record Encryption for OAuth refresh tokens |
| Front end | Hotwire (Turbo / Stimulus), installable PWA |

## Setup

```bash
bundle install
bin/rails db:prepare
export CARNELIAN_OFFLINE_MODE=true   # recommended for first boot / tests
bin/rails test
SOLID_QUEUE_IN_PUMA=1 bin/dev -p 3000
```

For live Gmail, leave `CARNELIAN_OFFLINE_MODE` unset. Configure Google OAuth via Rails encrypted credentials (`google.client_id` / `google.client_secret`). Keep `config/master.key` out of git.

`bin/dev` runs Puma with the Solid Queue plugin so recurring sync and digests keep working. Alternatively run `bin/rails server` and `bin/jobs` as two processes.

## Account settings worth knowing

Per-account toggles on the account settings page:

| Setting | Effect |
|---------|--------|
| LLM enrichment | Async Watchtower summaries after routing |
| LinkedIn DMs only | Focus real DMs; mute other LinkedIn mail |
| File job applications | ATS / application-status mail → Hold + Applications |
| Auto-route Suspect | Apply Suspect without review when heuristics fire |

## Configuration

| Variable | Purpose |
|----------|---------|
| `CARNELIAN_INFERENCE_URL` / `OPENAI_BASE_URL` | Chat completions base (default `http://127.0.0.1:8080/v1`) |
| `CARNELIAN_INFERENCE_API_KEY` / `OPENAI_API_KEY` | Optional Bearer API key for inference; the first variable takes precedence |
| `CARNELIAN_OFFLINE_MODE` | Use mock Gmail/inference clients (required for offline tests) |
| `SOLID_QUEUE_IN_PUMA` | Run Solid Queue inside Puma (`bin/dev` defaults this to `1`) |
| `NEXTCLOUD_URL` / `NEXTCLOUD_USER` / `NEXTCLOUD_PASSWORD` | Optional WebDAV export target |
| `CARNELIAN_STORAGE_INSECURE_SSL` | Allow insecure TLS to a local WebDAV server |
| `APP_HOST` | Public app URL used in notification links (default `http://127.0.0.1:3000`) |
| `CARNELIAN_ARTIFACT_DIR` | Directory for rake export artifacts (default `tmp/carnelian-artifacts`) |
| `CARNELIAN_MCP_TOKEN` | Bearer token for `/mcp` (k8s Secret preferred; credentials dig `:mcp, :token` fallback) |
| `CARNELIAN_MCP_ALLOWED_HOSTS` | Comma-separated Host values beyond loopback (Tailscale MagicDNS hostname, etc.) |
| `CARNELIAN_FORCE_SSL` | When `true`, enable `assume_ssl`/`force_ssl` behind Tailscale Ingress TLS |

Do not commit personal emails, export CSVs, LAN IPs, or private hostnames. Export helpers write under `tmp/carnelian-artifacts/` (gitignored). A synthetic sample lives at [`examples/export_sample.csv`](examples/export_sample.csv).

### WebDAV publish example

```bash
bin/rails "email:publish_to_nextcloud[examples/export_sample.csv,Carnelian-Exports]"
```

### Founder / recruiter leads export

CSV/JSON experiments for inbound **founder/operator** outreach and personalized **recruiter/agency demand** (no job digests). Deterministic shortlist first, local LLM verify/extract second. Artifacts stay under `tmp/carnelian-artifacts/` (gitignored).

```bash
# One-shot exports (all active accounts, or pass one email/id). Optional model override:
bin/rails "email:export_founder_leads[all]"
bin/rails "email:export_recruiter_leads[all]"
bin/rails "email:export_founder_leads[you@example.com,gemma4-27b]"

# Year-by-year pipeline (default: Solid Queue job chain). Each year backfills
# that calendar year, runs both exports, writes *_through_YYYY.csv snapshots,
# then enqueues the next year until complete:
bin/rails "email:export_leads_yearly[2023,2026,gemma4-12b]"

# Inline (no queue): CARNELIAN_YEARLY_MODE=sync bin/rails "email:export_leads_yearly[2023,2026,gemma4-12b]"

# Backfill tech stack onto accepted lead artifacts (deterministic + local LLM):
bin/rails "email:enrich_lead_tech_stacks[all,gemma4-12b]"
# Inline / force re-extract: CARNELIAN_YEARLY_MODE=sync CARNELIAN_TECH_STACK_FORCE=1 bin/rails "email:enrich_lead_tech_stacks[recruiter]"
```

Writes `founder_leads.*` / `recruiter_leads.*` plus yearly snapshots. Re-runs skip message IDs already present in each accepted JSONL. Tech stack is extracted when the email names concrete languages/frameworks via `EnrichLeadTechStackJob` / `email:enrich_lead_tech_stacks`.

## MCP (Streamable HTTP)

Authenticated MCP endpoint for remote assistants on the private Tailscale
tailnet (`tag:grokbot` → `tag:mcp:443`). Mounted at `/mcp`. **No Funnel** /
public Ingress — Tailscale only in lab.

### Auth

Every `/mcp` request **except** `GET /mcp/health` requires:

```http
Authorization: Bearer <CARNELIAN_MCP_TOKEN>
```

Missing or wrong token → `401`. Prefer `CARNELIAN_MCP_TOKEN` in the environment
(k8s Secret); Rails credentials `mcp.token` is a fallback. Never log or return
the raw token.

Health (unauthenticated liveness — no secrets, no DB write):

```bash
curl -fsS http://127.0.0.1:3000/mcp/health
# → {"ok":true}
```

### MCP Inspector (local)

1. `bin/rails s` with `CARNELIAN_MCP_TOKEN` set (and `CARNELIAN_OFFLINE_MODE=true` for dogfood).
2. Open MCP Inspector and connect to Streamable HTTP URL:
   - Local: `http://127.0.0.1:3000/mcp`
   - Lab (after Tailscale Operator): `https://carnelian-mcp.<tailnet>.ts.net/mcp`
3. Add header `Authorization: Bearer <token>` (same value as `CARNELIAN_MCP_TOKEN`).
4. Expect `initialize` / tool list to succeed. v1 read tools:
   `opportunities_search`, `opportunity_thread_detail`, `analyze_chat_read`,
   `sync_status`. Opportunity-shaped results always include a required
   `source` object (`email_account_id`, `mailbox_email`, `account_name`).
   `sync_status` returns `{ accounts, account_count, configured, ... }` with
   per-account `last_synced_at` / `last_sync_status` / `last_sync_error` /
   `message_count`; when no mailboxes exist it sets `configured: false` with an
   explicit message instead of a bare `[]`.

### Safety

- Read tools only in v1; write tools (`analyze_chat_ask`, `sync_enqueue`) deferred.
- Opportunity payloads always include a `source` mailbox object
  (`email_account_id`, `mailbox_email`, `account_name`).
- Rate-limited via Rack::Attack on `/mcp` (per IP + token fingerprint).
- Service tagged `tag:mcp` (shared ACL bucket with Circles MCP). ACL paste only
  — do not apply from agents.

### AM5 Fedora k3s (lab)

Manifests live under [`deploy/k8s/`](deploy/k8s/): namespace, PVC (SQLite),
ConfigMap, Secret example, migrate Job, Deployment `replicas: 1`, ClusterIP
Service plus Tailscale L7 Ingress (`ingressClassName: tailscale`, TLS host
`carnelian-mcp`, tags `tag:k8s,tag:mcp`). **No Funnel.**

- Apply guide: [`deploy/k8s/README.md`](deploy/k8s/README.md)
- ACL paste (Brian only): [`deploy/k8s/acl-snippet.jsonc`](deploy/k8s/acl-snippet.jsonc)
- Connect checklist: [`deploy/k8s/CONNECT_CHECKLIST.md`](deploy/k8s/CONNECT_CHECKLIST.md)

## PR review (Shrek)

Free automated gates (diff ≤150 + invariant scan + sticky verdict) plus Composer five-checks via `.cursor/rules/code-review.mdc` — no paid APIs. Merge when CI is green and sticky `Verdict: APPROVED`. Usage: [`.cursor/RULES_USAGE.md`](.cursor/RULES_USAGE.md).

## Documentation

- [`AGENTS.md`](AGENTS.md) — agent invariants (offline tests, PII, deterministic-first routing)
- [`.cursor/RULES_USAGE.md`](.cursor/RULES_USAGE.md) — Composer Shrek review + sticky verdict
- [`deploy/k8s/`](deploy/k8s/) — MCP Tailscale / k3s deploy (AM5)

## License

[MIT](LICENSE)
