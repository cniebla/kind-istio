# Helper Scripts

Utility scripts for cluster and application management.

## Scripts

| Script | Description |
|--------|-------------|
| `bootstrap.sh` | Idempotent lab bring-up (lean by default; `--with-observability` for the full stack) |
| `check-versions.sh` | Verify kind/kubectl/istioctl against the README matrix |
| `init-argocd.sh` | Install Argo CD and apply the root Application (`--with-observability` optional) |
| `get-argocd-password.sh` | Retrieve Argo CD admin password |
| `port-forward.sh` | Port-forward the Argo CD UI (Bookinfo uses Kind :30000, not this script) |
| `observability-ui.sh` | Port-forward all observability UIs (Grafana, Prometheus, etc.) |
| `configure-metallb.sh` | Auto-detect Docker subnet and configure MetalLB IP address pool |
| `test-setup.sh` | Validate the entire setup (cluster, Istio, ArgoCD, Bookinfo) |

## bootstrap.sh

Idempotent bring-up. Lean profile is the default.

```bash
./bootstrap.sh
./bootstrap.sh --with-observability
./bootstrap.sh --recreate --with-observability
```

Runs version check, Kind, `istioctl` install, Argo CD, MetalLB pool, and
optionally the observability Application. See the root `README.md` for
lean vs full.

## init-argocd.sh

Installs Argo CD and applies the root Application. The public HTTPS repo needs no credentials; private forks can pass `--ssh-key` or `--token`.

```bash
# Public HTTPS repo (no credentials)
./init-argocd.sh --skip-credentials
./init-argocd.sh --skip-credentials --with-observability

# Interactive mode (prompts for credentials)
./init-argocd.sh

# With SSH key
./init-argocd.sh --ssh-key ~/.ssh/id_ed25519

# With GitHub token
./init-argocd.sh --token ghp_xxxxxxxxxxxx
```

### What it does

1. Creates the `argocd` namespace
2. Installs Argo CD v3.5.0 (server-side apply)
3. Waits for all pods to be ready
4. Skips repo credentials unless `--ssh-key` / `--token` (public HTTPS)
5. Applies the root Application
6. Optionally applies observability (`--with-observability`)
7. Displays access instructions

## get-argocd-password.sh

Retrieves the initial ArgoCD admin password.

```bash
./get-argocd-password.sh
```

## port-forward.sh

Port-forwards the Argo CD UI only.

```bash
./port-forward.sh
# Argo CD: https://localhost:8081
# Bookinfo: http://localhost:30000/productpage (Kind NodePort; no extra forward)
```

## observability-ui.sh

Port-forwards all observability UIs for local access.

```bash
# Forward all UIs
./observability-ui.sh

# Forward specific services
./observability-ui.sh --grafana
./observability-ui.sh --prometheus
./observability-ui.sh --kiali
./observability-ui.sh --jaeger
./observability-ui.sh --loki
```

### Access Points

| Service | URL | Description |
|---------|-----|-------------|
| Grafana | http://localhost:3000 | Dashboards & Loki logs (admin/admin) |
| Prometheus | http://localhost:9091 | Metrics queries (UI is `/query`) |
| Kiali | http://localhost:20001/kiali/ | Service mesh console |
| Jaeger | http://localhost:16686/jaeger/ | Distributed tracing |
| Loki | http://localhost:3100/ready | Log aggregation API (use Grafana Explore) |

## configure-metallb.sh

Auto-detects the kind Docker network subnet and configures MetalLB's IP address pool.

```bash
./configure-metallb.sh
```

### What it does

1. Inspects the `kind` Docker network to determine the subnet (e.g. `172.18.0.0/16`)
2. Computes a safe IP range at the top of that subnet (e.g. `172.18.255.200-172.18.255.250`)
3. Waits for the MetalLB controller to be ready
4. Applies the `IPAddressPool` and `L2Advertisement` resources

Run this once after MetalLB is deployed by ArgoCD. Required if your Docker network uses a non-default subnet.

## test-setup.sh

Validates the entire environment setup.

```bash
# Basic test (no HTTP calls)
./test-setup.sh

# Full test including HTTP access tests
./test-setup.sh --full
```

### What it tests

1. **Prerequisites**: Podman or Docker, Kind, kubectl, istioctl
2. **Cluster**: Kind cluster exists, nodes ready
3. **Istio**: Namespace, Istiod, ingress gateway, control plane
4. **Argo CD**: Namespace, pods, applications, sync status
5. **MetalLB**: Speaker/controller, IP pool, ingress EXTERNAL-IP
6. **Bookinfo**: Namespace, sidecars, services, Istio resources, STRICT PeerAuthentication
7. **Observability**: Stack in namespace `observability` (skipped if not deployed)
8. **HTTP Access** (`--full`): Productpage via MetalLB / :8888 / :30000; in-mesh details via the app container (mTLS)

## Making Scripts Executable

```bash
chmod +x *.sh
```
