# Observability Stack

Resource-constrained observability addons. **Opt-in**: not part of the App of Apps.
Install with `./scripts/bootstrap.sh --with-observability`. Runs in namespace
`observability` (`istio-injection: disabled`). Jaeger uses emptyDir (traces last
the pod lifetime). Grafana `admin`/`admin` and anonymous Admin are lab-only.

## Components

| Component | Purpose | Memory Limit | Retention |
|-----------|---------|--------------|-----------|
| Prometheus | Metrics collection | 1Gi | 1 day / 1GB |
| Grafana | Dashboards & visualization | 256Mi | N/A |
| Kiali | Service mesh console | 512Mi | N/A |
| Jaeger | Distributed tracing | 512Mi | 24 hours |
| Loki | Log aggregation | 1Gi | 24 hours |
| Alloy | Log collector (DaemonSet) | 128Mi per node | N/A |

## Resource Summary

Total memory limits: ~3.5Gi (+ 128Mi per node for Alloy)

## Quick Start

Use the convenience script to port-forward all UIs:

```bash
./scripts/observability-ui.sh
```

Or forward individual services:

```bash
./scripts/observability-ui.sh --grafana
./scripts/observability-ui.sh --prometheus
./scripts/observability-ui.sh --kiali
./scripts/observability-ui.sh --jaeger
./scripts/observability-ui.sh --loki
```

## URLs

| Service | URL | Credentials |
|---------|-----|-------------|
| Grafana | http://localhost:3000 | admin/admin (anonymous Admin is also enabled) |
| Prometheus | http://localhost:9091 | N/A (Prometheus 3 UI is `/query`) |
| Kiali | http://localhost:20001/kiali/ | N/A (anonymous) |
| Jaeger | http://localhost:16686/jaeger/ | N/A (Jaeger 2 `base_path` is `/jaeger`) |
| Loki | http://localhost:3100/ready | N/A (API only; query logs in Grafana Explore) |

Pods run in namespace **`observability`** (`kubectl get pods -n observability`),
not `istio-system`. Tracing path: Telemetry CR in `istio-system` → Zipkin on
`zipkin.observability:9411` → Jaeger. The lean profile still applies the
Telemetry CR; Envoy drops spans until this stack exists.

Generate Bookinfo traffic before opening Kiali Traffic Graph or Grafana Mesh
(an empty last-1m graph is expected after idle). Grafana **Explore** is the Loki
UI; `http://localhost:3100/ready` is a health check, not a dashboard.

## Grafana Dashboards

Sidecar-mesh dashboards (Istio folder): Mesh, Service, Workload, Performance,
Control Plane. The sample pack may also list **Ztunnel** and **Wasm** dashboards;
this lab is sidecar-only, so those stay empty.

## Querying Logs with Loki

In Grafana, go to **Explore** and select **Loki** as the datasource.

### Example LogQL Queries

```logql
# All logs from bookinfo namespace
{namespace="bookinfo"}

# Productpage container logs
{namespace="bookinfo", container="productpage"}

# Istio sidecar proxy logs
{namespace="bookinfo", container="istio-proxy"}

# Filter for errors (case insensitive)
{namespace="bookinfo"} |~ "(?i)error"

# Istiod control plane logs
{namespace="istio-system", pod=~"istiod.*"}

# All logs containing a specific trace ID
{namespace="bookinfo"} |= "trace_id_here"

# Rate of log lines per minute
rate({namespace="bookinfo"}[1m])
```

### Available Labels

| Label | Description |
|-------|-------------|
| `namespace` | Kubernetes namespace |
| `pod` | Pod name |
| `container` | Container name |
| `job` | Either "pods" or "varlogs" |

## Architecture

```
namespace observability (istio-injection: disabled)

┌─────────────┐     ┌─────────────┐     ┌─────────────┐
│    Alloy    │────▶│    Loki     │◀────│   Grafana   │
│ (DaemonSet) │     │  (storage)  │     │   (query)   │
└─────────────┘     └─────────────┘     └─────────────┘
       │                                       │
       ▼                                       ▼
  /var/log/pods                          Dashboards

Jaeger (zipkin.observability:9411) ← Istio Telemetry provider "jaeger"
Kiali ← Prometheus + Grafana + Jaeger in this namespace
```

## Modifications from Upstream

These manifests are based on Istio 1.30.3 samples/addons with:

1. **Resource limits added** - Prevents unbounded memory consumption
2. **Reduced retention** - 1 day for Prometheus, 24h for Loki; Jaeger uses emptyDir
3. **Reduced Loki storage** - PVC reduced from 10Gi to 2Gi
4. **Removed pod anti-affinity** - For single-node Kind cluster compatibility
5. **Removed Loki sidecar** - Rules sidecar not needed for basic logging
6. **Grafana Alloy instead of Promtail** - Promtail reached EOL in March 2026; Alloy is the official OSS successor and keeps the same Loki labels (`namespace`, `pod`, `container`, `job`)
7. **Namespace `observability`** - not `istio-system`; `istio-injection: disabled`

## Customization

Edit manifest files and push to git. ArgoCD will automatically sync changes.

### Adjusting Retention

- **Prometheus**: Edit `--storage.tsdb.retention.time` in `prometheus.yaml`
- **Loki**: Edit `retention_period` in `loki.yaml` ConfigMap
- **Jaeger**: Traces live in an `emptyDir` (pod lifetime). Recreate the Jaeger pod to clear them.

### Adjusting Resources

Modify the `resources.limits` and `resources.requests` sections in each manifest.
