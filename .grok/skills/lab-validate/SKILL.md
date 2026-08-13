---
name: lab-validate
description: Validate the Kind + Istio + Argo CD lab and diagnose failures. Use when the user asks to test the setup, check cluster health, confirm Bookinfo or Argo CD, or run /lab-validate.
---

# Lab validate

Run the project test script first:

```bash
./scripts/test-setup.sh
```

Add `--full` only when the user wants HTTP checks (productpage plus in-mesh
`details` connectivity).

## How to interpret failures

- **Prerequisites**: install or upgrade the missing CLI to the versions in `README.md`.
- **Kind cluster**: `./cluster/start.sh`. Confirm context `kind-istio-learning`.
- **Istio**: `istioctl install -f infrastructure/istio/istio-operator.yaml -y`, then `istioctl analyze` and `kubectl get pods -n istio-system`.
- **Argo CD**: `./scripts/init-argocd.sh`. Check `kubectl get applications -n argocd` for Synced/Healthy.
- **MetalLB / LoadBalancer `<pending>`**: `./scripts/configure-metallb.sh` and `kubectl get pods -n metallb-system`.
- **Bookinfo sidecars not 2/2**: namespace must have `istio-injection=enabled`; restart deployments after labeling.
- **Productpage unreachable from macOS**: MetalLB IPs are not on the host network. Port-forward the ingress gateway or use Kind mappings `8888→80`.

## Extra probes

```bash
kubectl get nodes -o wide
kubectl get applications -n argocd
istioctl proxy-status
istioctl analyze -n bookinfo
kubectl get pods -n bookinfo
kubectl get svc istio-ingressgateway -n istio-system
```

Report what passed, what failed, and the exact command that fixes each failure.
Do not claim the lab works if `./scripts/test-setup.sh` failed.
