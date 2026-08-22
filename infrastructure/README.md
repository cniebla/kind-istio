# Infrastructure Components

Platform-level components that provide the foundation for application workloads.

## Components

| Component | Directory | Description |
|-----------|-----------|-------------|
| Istio | `istio/` | Service mesh for traffic management and observability |
| ArgoCD | `argocd/` | GitOps continuous delivery |
| MetalLB | `metallb/` | Load balancer for `LoadBalancer` service types |
| Observability | `observability/` | Prometheus, Grafana, Kiali, Jaeger, Loki, Alloy |

## Installation Order

Use `./scripts/bootstrap.sh` (add `--with-observability` on 32 GB hosts).

1. **Kind** — `./cluster/start.sh`
2. **Istio** — `istioctl` (webhook must exist before Bookinfo pods)
3. **Argo CD** — App of Apps (MetalLB, Bookinfo, mesh Telemetry)
4. **MetalLB pool** — `./scripts/configure-metallb.sh` after the speaker is up
5. **Observability** — only if `--with-observability` (namespace `observability`)

## Istio

Service mesh providing:
- Traffic management (routing, load balancing)
- Security (mTLS, authorization policies)
- Observability (metrics, tracing, logging)

See [istio/README.md](istio/README.md) for details.

## ArgoCD

GitOps controller providing:
- Declarative application deployment
- Automated sync from Git repository
- Application health monitoring
- Rollback capabilities

See [argocd/README.md](argocd/README.md) for details.

## MetalLB

Load balancer providing:
- Real external IPs for `LoadBalancer` service types (no more `<pending>`)
- L2 advertisement via ARP on the Docker bridge network
- IP pool auto-configured from the kind Docker network subnet

See [metallb/README.md](metallb/README.md) for details.

## Observability

Complete monitoring stack deployed via ArgoCD (~3.5Gi memory):

| Component | Purpose |
|-----------|---------|
| Prometheus | Metrics collection (1-day retention) |
| Grafana | Dashboards with Istio + Loki datasources |
| Kiali | Service mesh topology visualization |
| Jaeger | Distributed tracing (emptyDir, pod lifetime) |
| Loki | Log aggregation (24-hour retention) |
| Alloy | Log collector (DaemonSet on each node) |

Access all UIs with: `./scripts/observability-ui.sh`

See [observability/README.md](observability/README.md) for details.

## Namespace Layout

| Namespace | Purpose |
|-----------|---------|
| `istio-system` | Istio control plane (istiod, ingress gateway) |
| `argocd` | Argo CD server and controllers |
| `metallb-system` | MetalLB controller and speaker (L2, no FRR-K8s) |
| `bookinfo` | Demo app (sidecar injection, STRICT mTLS) |
| `observability` | Optional Prometheus/Grafana/Kiali/Jaeger/Loki/Alloy |
