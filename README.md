# Kind + Istio + ArgoCD Learning Environment

A local Kubernetes learning environment using Kind, with Istio service mesh and ArgoCD for GitOps-based deployments.

## Version Matrix

| Component | Version |
|-----------|---------|
| Kubernetes | v1.36.1 |
| Kind | v0.32.0 |
| Istio | 1.30.3 |
| Argo CD | v3.5.0 |
| MetalLB | 0.16.1 |

Observability addons follow the Istio 1.30.3 samples (resource-capped for Kind), except log collection, which uses Grafana Alloy because Promtail reached end of life in March 2026.

## Prerequisites

- [Podman](https://podman.io/) 6+ with a running machine (`podman machine start`), or Docker Desktop. Compose is not required.
- [Kind](https://kind.sigs.k8s.io/) v0.32.0+
- [kubectl](https://kubernetes.io/docs/tasks/tools/) v1.36+
- [istioctl](https://istio.io/latest/docs/setup/getting-started/#download) v1.30.3

## Quick Start

```bash
# 1. Create the Kind cluster
./cluster/start.sh

# 2. Install Istio (gateway uses LoadBalancer type)
istioctl install -f infrastructure/istio/istio-operator.yaml -y

# 3. Initialize ArgoCD (select "Skip" at credentials prompt — public HTTPS repo)
./scripts/init-argocd.sh
# ArgoCD auto-deploys: MetalLB, bookinfo, observability

# 4. Configure MetalLB IP pool (run once after ArgoCD deploys MetalLB)
./scripts/configure-metallb.sh

# 5. Get the ingress gateway external IP
kubectl get svc istio-ingressgateway -n istio-system

# 6. Access bookinfo
# http://<EXTERNAL-IP>/productpage

# 7. Access ArgoCD UI
./scripts/port-forward.sh
# Open https://localhost:8081
```

## Project Structure

```
kind-istio/
├── AGENTS.md         # Grok project rules (shared with colleagues)
├── .grok/            # Grok permissions, rules, and lab skills
├── cluster/          # Kind cluster configuration and lifecycle scripts
├── infrastructure/   # Platform components
│   ├── istio/        # Istio installation and gateway config
│   ├── argocd/       # Argo CD installation and app definitions
│   ├── metallb/      # MetalLB IP pool configuration
│   └── observability/# Prometheus, Grafana, Kiali, Jaeger, Loki, Alloy
├── apps/             # Application workloads
│   └── bookinfo/     # Istio Bookinfo demo application
└── scripts/          # Helper scripts
```

## Cluster Management

```bash
# Start/create cluster
./cluster/start.sh

# Check cluster status
./cluster/status.sh

# Stop/delete cluster
./cluster/stop.sh
```

## Bookinfo Demo Application

The [Bookinfo](https://istio.io/latest/docs/examples/bookinfo/) application demonstrates Istio features:

- **productpage**: Main UI (Python)
- **details**: Book information (Ruby)
- **reviews**: Book reviews with 3 versions (Java)
- **ratings**: Star ratings (Node.js)

Access after deployment:
```bash
export GW=$(kubectl get svc istio-ingressgateway -n istio-system -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
# http://$GW/productpage
```

## Learning Resources

- [Istio Documentation](https://istio.io/latest/docs/)
- [ArgoCD Documentation](https://argo-cd.readthedocs.io/)
- [Kind Documentation](https://kind.sigs.k8s.io/)
