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

Lean profile (16 GB class; no observability stack):

```bash
./scripts/check-versions.sh
./scripts/bootstrap.sh
```

Full profile (explicit; ~3.5 GiB extra for Prometheus/Grafana/Kiali/Jaeger/Loki/Alloy):

```bash
./scripts/bootstrap.sh --with-observability
```

Host RAM is a **hint** only. Observability is never auto-enabled.

```bash
# Recreate from scratch
./scripts/bootstrap.sh --recreate --with-observability

# Validate
./scripts/test-setup.sh --full
```

Access:

- Bookinfo: http://localhost:30000/productpage (or the MetalLB EXTERNAL-IP on Linux)
- Argo CD: `./scripts/port-forward.sh` → https://localhost:8081
- Observability (full profile): `./scripts/observability-ui.sh`

Argo CD syncs from Git `HEAD`. Push before you expect Application YAML changes to land.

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
