# Reviews 90/10 canary

Shifts `reviews` to 90% v1 and 10% v2. Default Bookinfo stays round-robin across v1/v2/v3.

```bash
# Live experiment (Argo CD selfHeal reverts this unless you disable it)
kubectl apply -f apps/bookinfo/overlays/reviews-90-10/reviews-virtualservice.yaml

# Persist: copy this VirtualService into apps/bookinfo/virtualservice.yaml
# (or a feature branch), commit, and push.
```
