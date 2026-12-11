# Carnelian MCP on homelab k3s

Phase D/E of the locked MCP + Tailscale plan. **SQLite + PVC**, `replicas: 1`, ClusterIP + Tailscale Operator, shared **`tag:mcp`**. No Funnel.

## Prerequisites

- Always-on Fedora host with k3s Ready
- Tailscale Kubernetes Operator installed
- Homelab container image built from this repo’s `Dockerfile` and pushed to a registry the node can pull (`registry.local/carnelian:latest` placeholder in manifests)
- `RAILS_MASTER_KEY` and a long random `CARNELIAN_MCP_TOKEN`

## Apply order

Secret must exist **before** `kubectl apply -k` (Deployment `secretRef` + `db-prepare` initContainer).

```bash
# 1. Namespace (so the Secret has a home)
kubectl apply -f deploy/k8s/namespace.yaml

# 2. Secret (never commit secret.yaml)
cp deploy/k8s/secret.example.yaml /tmp/carnelian-secret.yaml
# edit values, then:
kubectl apply -f /tmp/carnelian-secret.yaml
shred -u /tmp/carnelian-secret.yaml  # or equivalent

# 3. Rest of the stack (PVC, ConfigMap, Deployment, Service)
kubectl apply -k deploy/k8s/

# 4. Confirm Deployment Ready
kubectl -n carnelian rollout status deploy/carnelian
```

Schema prep runs in the Deployment **initContainer** (`db:prepare`) so it serializes against the RWO SQLite PVC before Puma starts. Optional one-shot Job: `kubectl apply -f deploy/k8s/migrate-job.yaml` (not in the default kustomize set — avoid running Job and Deploy against the PVC at the same time).

Image override without editing YAML:

```bash
kubectl -n carnelian set image deploy/carnelian \
  web=YOUR_REGISTRY/carnelian:TAG \
  db-prepare=YOUR_REGISTRY/carnelian:TAG
```

Update ConfigMap `CARNELIAN_MCP_ALLOWED_HOSTS` with the real MagicDNS FQDN (`carnelian-mcp.<tailnet>.ts.net`).

## Tailscale

L7 Ingress (`deploy/k8s/ingress.yaml`):

- `ingressClassName: tailscale`
- TLS host `carnelian-mcp` → `https://carnelian-mcp.<tailnet>.ts.net`
- Annotations: `tailscale.com/tags: "tag:k8s,tag:mcp"`
- **No Funnel.** Do not also set Service `tailscale.com/expose` (hostname clash).

Prereq: Tailnet **MagicDNS** + **HTTPS Certificates** enabled (admin DNS page).

Paste [`acl-snippet.jsonc`](./acl-snippet.jsonc) into the Tailscale ACL policy yourself. Agents must not apply ACL changes.

URL shape: `https://carnelian-mcp.<tailnet>.ts.net`  
Bearer still required on `/mcp` (not on `/mcp/health`).

Mission Control Jobs UI: `/jobs` (HTTP Basic — password defaults to `CARNELIAN_MCP_TOKEN`, or set `MISSION_CONTROL_HTTP_BASIC_*`). Sidebar **Jobs** link. Optional `UPTIME_KUMA_PUSH_URL_SYNC` for sync/backfill Push heartbeats (no-op when unset).

## Connect checklist

See [`CONNECT_CHECKLIST.md`](./CONNECT_CHECKLIST.md).

## Local inference after reboot

Idle local inference may be scaled to replicas **0**. Wake with your lab's inference session helper, then point `CARNELIAN_INFERENCE_URL` at the in-cluster OpenAI-compatible endpoint (see ConfigMap). Unreachable inference warns once via ntfy.

## Gmail sync empty / re-auth

Fresh PVC has schema but **no** `EmailAccount` rows. MCP `sync_status` then
returns `configured: false` (not a silent `[]`). Operator steps:
[`GMAIL_SYNC_RECOVERY.md`](./GMAIL_SYNC_RECOVERY.md).

## Invariants

| Rule | Value |
|------|--------|
| Replicas | **1** — do not scale horizontally on SQLite |
| Service type | **ClusterIP** only |
| Funnel | **Off** |
| Writes | Deferred (`analyze_chat_ask`, `sync_enqueue`) |
| Solid Queue | `SOLID_QUEUE_IN_PUMA=true` |
