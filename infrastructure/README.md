# Infrastructure Components

Platform-level components. Bring-up is `./scripts/bootstrap.sh` in the repo root
(add `--with-observability` for the optional stack). This folder is not a
second install path.

## Who mutates what

| Layer | Owner | Notes |
|-------|--------|--------|
| Kind | `cluster/start.sh` | Called by bootstrap |
| Istio control plane + ingress | `istioctl install -f infrastructure/istio/istio-operator.yaml` | **Not** an Argo CD Application. The mutating webhook must exist before Bookinfo pods are created. |
| Mesh Telemetry CR | Argo CD `istio-telemetry` | `infrastructure/istio/telemetry.yaml` |
| MetalLB Helm chart | Argo CD `metallb` | L2 speaker only (no FRR-K8s) |
| MetalLB IP pool | Git default + `configure-metallb.sh` | Argo ignores `/spec/addresses` so the live range can differ from Git |
| Bookinfo | Argo CD `bookinfo` | From `apps/bookinfo/` |
| Observability | Argo CD `observability` | Applied only with `--with-observability`; path `infrastructure/observability` |

Argo CD syncs from GitHub `HEAD`, not the working tree. Push before you expect
those Applications to change.

## Components

| Component | Directory | Description |
|-----------|-----------|-------------|
| Istio | `istio/` | Operator manifest (istioctl) + Telemetry CR |
| Argo CD | `argocd/` | GitOps controller and App of Apps |
| MetalLB | `metallb/` | L2 IP pool for `LoadBalancer` services |
| Observability | `observability/` | Optional Prometheus, Grafana, Kiali, Jaeger, Loki, Alloy |

## Installation Order

`./scripts/bootstrap.sh` runs this sequence:

1. **Kind** — `./cluster/start.sh`
2. **Istio** — `istioctl` (webhook before Bookinfo)
3. **Argo CD** — App of Apps (MetalLB, Bookinfo, mesh Telemetry)
4. **MetalLB pool** — `./scripts/configure-metallb.sh` after the controller exists
5. **Observability** — only if `--with-observability` (namespace `observability`)

## Namespace Layout

| Namespace | Purpose |
|-----------|---------|
| `istio-system` | Istio control plane (istiod, ingress gateway) |
| `argocd` | Argo CD server and controllers |
| `metallb-system` | MetalLB controller and speaker (L2, no FRR-K8s) |
| `bookinfo` | Demo app (sidecar injection, STRICT mTLS) |
| `observability` | Optional Prometheus/Grafana/Kiali/Jaeger/Loki/Alloy |

See each subdirectory README for details.
