# Carnelian MCP connect checklist

Run after manifests are applied on **homelab Fedora k3s** and an admin pastes the ACL snippet. Do not enable Funnel.

Replace `<tailnet>` and set `CARNELIAN_MCP_TOKEN` in your shell.

1. On the k3s node: confirm Ready; Deployment `replicas: 1` and PVC `carnelian-storage` Bound.
2. Confirm Service `carnelian-mcp` is **ClusterIP**; Ingress `carnelian` uses `ingressClassName: tailscale` + TLS host `carnelian-mcp`; no public Ingress / LoadBalancer / Funnel. Tailnet HTTPS Certificates enabled.
3. From an admin machine: `tailscale status` shows `carnelian-mcp` tagged with `tag:mcp` (and usually `tag:k8s`).
4. From an **ACL-allowed** node:
   `curl -fsS https://carnelian-mcp.<tailnet>.ts.net/mcp/health`  
   Expect `{"ok":true}` (health is unauthenticated by plan lock).
5. Same node: MCP initialize / list tools with `Authorization: Bearer $CARNELIAN_MCP_TOKEN` (Inspector or curl against `/mcp`).
6. Call `sync_status` then `opportunities_search` with `limit: 5`.
   - `sync_status` must return an object with `accounts` / `account_count` / `configured` (never a bare `[]`). If `configured: false`, stop and follow [`GMAIL_SYNC_RECOVERY.md`](./GMAIL_SYNC_RECOVERY.md) — do not expect opportunities until an account is OAuth-connected on the PVC.
   - When configured, confirm a per-account row includes `last_synced_at`, `last_sync_status`, `last_sync_error`, `message_count`.
   - Opportunity rows must include `source.mailbox_email` / `source.email_account_id`.
7. Pick one id → `opportunity_thread_detail` → `analyze_chat_read`; confirm `source` on both.
8. From a **non-mcp-allowed** identity (or ACL test): confirm TCP to `carnelian-mcp:443` denied or other hosts unreachable per ACL test.
9. Confirm app logs show tool names + ids + mailbox source ids, **never** the bearer token.
10. Confirm Funnel disabled for this hostname; Service remains under **`tag:mcp`**.
11. (Deferred writes only) From the Carnelian pod, confirm `CARNELIAN_INFERENCE_URL` reaches the lab inference endpoint.
