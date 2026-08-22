# Kind + Istio + ArgoCD Learning Environment

A local Kubernetes learning environment using Kind, with Istio service mesh and Argo CD for GitOps-based deployments.

Bring-up is `./scripts/bootstrap.sh`. Subdirectory READMEs describe what lives in that folder; they are not a second install path.

## Version Matrix

| Component | Version |
|-----------|---------|
| Kubernetes | v1.36.1 |
| Kind | v0.32.0 |
| Istio | 1.30.3 |
| Argo CD | v3.5.0 |
| MetalLB | 0.16.1 |

Observability addons follow the Istio 1.30.3 samples (resource-capped for Kind), except log collection, which uses Grafana Alloy because Promtail reached end of life in March 2026.

Confirm CLIs with `./scripts/check-versions.sh`. Put current `kind`, `kubectl`, and `istioctl` first on `PATH` (for example `~/.local/bin`). The gcloud SDK kubectl stub reports `v0.0.0-master` and is not usable.

## Prerequisites

- [Podman](https://podman.io/) **6+** with a running machine (`podman machine start`), **or** a working Docker engine. Scripts prefer Podman 6+ and fall back to Docker (including older Linux Docker). Compose is not required.
- [Kind](https://kind.sigs.k8s.io/) v0.32.0+
- [kubectl](https://kubernetes.io/docs/tasks/tools/) v1.36+
- [istioctl](https://istio.io/latest/docs/setup/getting-started/#download) v1.30.3

## Profiles

| | Lean (default) | Full (`--with-observability`) |
|--|----------------|-------------------------------|
| RAM target | 16 GB host / small VM | 32 GB class; ~3.5 GiB extra |
| Namespaces | `istio-system`, `argocd`, `metallb-system`, `bookinfo` | plus `observability` |
| Argo CD apps | `root`, `metallb`, `metallb-config`, `bookinfo`, `istio-telemetry` | plus `observability` |
| Workloads | Kind, Istio (no egress), Argo CD, MetalLB L2, Bookinfo | plus Prometheus, Grafana, Kiali, Jaeger, Loki, Alloy |

Host RAM is a **hint** only. Observability is never auto-enabled.

## Quick Start

```bash
./scripts/check-versions.sh
./scripts/bootstrap.sh                          # lean
./scripts/bootstrap.sh --with-observability     # full
./scripts/bootstrap.sh --recreate --with-observability
./scripts/test-setup.sh --full
```

Access:

- Bookinfo: http://localhost:30000/productpage (also http://localhost:8888/productpage). On Linux the MetalLB EXTERNAL-IP works too.
- Argo CD: `./scripts/port-forward.sh` → https://localhost:8081 (`./scripts/get-argocd-password.sh`)
- Observability (full profile): `./scripts/observability-ui.sh`

Argo CD syncs from Git **`HEAD`**, not the working tree. Push before you expect Application YAML changes to land.

## Who mutates what

| Layer | Owner | Why |
|-------|--------|-----|
| Kind node | `cluster/start.sh` | The machine, not a cluster app |
| Istio control plane + ingress | `istioctl` via bootstrap | Injection webhook must exist before Bookinfo pods |
| MetalLB, Bookinfo, Telemetry CR | Argo CD from GitHub `HEAD` | GitOps |
| Observability | Argo CD Application applied only with `--with-observability` | Optional ~3.5 GiB |
| MetalLB IP range | Git default `172.18.255.200-250`; `configure-metallb.sh` may rewrite live addresses | Argo ignores `/spec/addresses` |

## Project Structure

```
kind-istio/
├── AGENTS.md         # Grok project rules (shared with colleagues)
├── .grok/            # Grok permissions, rules, and lab skills
├── cluster/          # Kind cluster configuration and lifecycle scripts
├── infrastructure/   # Platform components
│   ├── istio/        # IstioOperator + mesh Telemetry CR
│   ├── argocd/       # Argo CD install + App of Apps
│   ├── metallb/      # MetalLB IP pool
│   └── observability/# Optional Prometheus, Grafana, Kiali, Jaeger, Loki, Alloy
├── apps/             # Application workloads
│   └── bookinfo/     # Istio Bookinfo demo
└── scripts/          # bootstrap.sh and helpers
```

## Cluster Management

```bash
./scripts/bootstrap.sh                  # create or complete bring-up
./scripts/bootstrap.sh --recreate       # delete Kind cluster, then bring up
./cluster/status.sh
./cluster/stop.sh --yes                 # delete the Kind cluster
```

`cluster/start.sh` and `cluster/stop.sh` are internals bootstrap calls. Use `--yes` for non-interactive delete/recreate.

## Bookinfo Demo Application

The [Bookinfo](https://istio.io/latest/docs/examples/bookinfo/) application demonstrates Istio features:

- **productpage**: Main UI (Python)
- **details**: Book information (Ruby)
- **reviews**: Book reviews with 3 versions (Java)
- **ratings**: Star ratings (Node.js)

Default mesh policy in `bookinfo` is **STRICT mTLS**. Traffic-shift examples: `apps/bookinfo/README.md` and `apps/bookinfo/overlays/reviews-90-10/`.

```bash
# Host (macOS or Linux)
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:30000/productpage

# Linux: MetalLB IP
export GW=$(kubectl get svc istio-ingressgateway -n istio-system -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
curl "http://$GW/productpage"
```

## Learning Resources

- [Istio Documentation](https://istio.io/latest/docs/)
- [ArgoCD Documentation](https://argo-cd.readthedocs.io/)
- [Kind Documentation](https://kind.sigs.k8s.io/)
