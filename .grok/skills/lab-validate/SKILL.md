---
name: lab-validate
description: Validate the Kind + Istio + Argo CD lab and diagnose failures. Use when the user asks to test the setup, check cluster health, confirm Bookinfo or Argo CD, or run /lab-validate.
---

# Lab validate

Run the project test script first:

```bash
./scripts/test-setup.sh
```

Add `--full` for HTTP checks (productpage plus in-mesh `details` connectivity under STRICT mTLS).

## How to interpret failures

- **Prerequisites**: `./scripts/check-versions.sh`. Install or upgrade CLIs to the versions in the root `README.md`. Prefer `~/.local/bin` over a gcloud kubectl stub.
- **Kind cluster**: `./scripts/bootstrap.sh` (or `./cluster/start.sh`). Confirm context `kind-istio-learning`.
- **Istio**: `istioctl install -f infrastructure/istio/istio-operator.yaml -y`, then `istioctl analyze` and `kubectl get pods -n istio-system`.
- **Argo CD**: `./scripts/init-argocd.sh --skip-credentials`. Check `kubectl get applications -n argocd` for Synced/Healthy. Observability appears only if bootstrap used `--with-observability`.
- **MetalLB / LoadBalancer `<pending>`**: `./scripts/configure-metallb.sh` and `kubectl get pods -n metallb-system` (controller + speaker only; no FRR).
- **Bookinfo sidecars not 2/2**: namespace must have `istio-injection=enabled`; restart deployments after labeling.
- **In-mesh curl fails**: do not curl from the `istio-proxy` container (bypasses outbound interception under STRICT mTLS). Use the app container or `http://localhost:30000/productpage`.
- **Productpage unreachable from macOS**: MetalLB IPs are not on the host network. Use Kind mappings `8888`/`30000` → NodePort **30000**, not container port 80.

## Extra probes

```bash
kubectl get nodes -o wide
kubectl get applications -n argocd
istioctl proxy-status
istioctl analyze -n bookinfo
kubectl get pods -n bookinfo
kubectl get peerauthentication -n bookinfo
kubectl get svc istio-ingressgateway -n istio-system
kubectl get pods -n observability   # full profile only
```

Report what passed, what failed, and the exact command that fixes each failure.
Do not claim the lab works if `./scripts/test-setup.sh` failed.
