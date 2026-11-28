# Reviews 90/10 Canary Overlay

Kustomize overlay that shifts Bookinfo `reviews` traffic to **90% v1** (no stars) and **10% v2** (black stars), overriding the default round-robin split across v1/v2/v3.

Preview the rendered manifests:

```bash
kubectl kustomize apps/bookinfo/overlays/reviews-90-10
```

## Workflow 1 — GitOps (Recommended)

Point the `bookinfo` Argo CD Application at this overlay on a feature branch (or PR to `main`):

1. Create a branch (for example `feature/reviews-canary`).
2. Update `infrastructure/argocd/apps/bookinfo-app.yaml`:
   - `spec.source.path: apps/bookinfo/overlays/reviews-90-10`
   - `spec.source.targetRevision: feature/reviews-canary` (optional if testing on a branch)
3. Commit and push; Argo CD syncs the canary weights declaratively.

## Workflow 2 — Temporary Live Experiment (Pause `selfHeal`)

Because `bookinfo` has `selfHeal: true`, an imperative `kubectl apply` is reverted within seconds unless auto-sync is paused first:

```bash
# 1. Pause automated selfHeal on the bookinfo Application
kubectl --context kind-istio-learning -n argocd patch application bookinfo \
  --type merge -p '{"spec":{"syncPolicy":{"automated":{"selfHeal":false}}}}'

# 2. Apply the Kustomize overlay live
kubectl --context kind-istio-learning apply -k apps/bookinfo/overlays/reviews-90-10

# 3. Verify (~90% v1 / ~10% v2)
./scripts/generate-traffic.sh --count 30

# 4. Re-enable selfHeal to snap back to Git HEAD (round-robin)
kubectl --context kind-istio-learning -n argocd patch application bookinfo \
  --type merge -p '{"spec":{"syncPolicy":{"automated":{"selfHeal":true}}}}'
```
