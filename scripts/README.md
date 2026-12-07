# Helper Scripts

Utility scripts for cluster and application management. All cluster-touching scripts source `lib/common.sh` and pin `--context kind-istio-learning` so they never mutate an unrelated kubeconfig context.

## Scripts

| Script | Description |
|--------|-------------|
| `bootstrap.sh` | Idempotent lab bring-up (reuses existing cluster unless `--recreate`; `--with-observability` for full stack) |
| `check-versions.sh` | Verify `kind`/`kubectl`/`istioctl` against the README matrix (warns on minor drift; `--strict` fails on drift) |
| `check-version-matrix.sh` | Static check that version numbers stay in sync across `README.md`, manifests, scripts, and `.tool-versions` |
| `init-argocd.sh` | Install Argo CD (with lean resource caps), apply `kind-istio` AppProject, and apply the root Application |
| `get-argocd-password.sh` | Retrieve Argo CD admin password (`--raw` prints only the password for scripting) |
| `port-forward.sh` | Port-forward the Argo CD UI (`--port <port>`, default `8081`) |
| `observability-ui.sh` | Port-forward all or selected observability UIs (flags are combinable, e.g. `--grafana --kiali`) |
| `configure-metallb.sh` | Auto-detect Podman/Docker `kind` network CIDR and configure MetalLB IP address pool |
| `configure-fork.sh` | Retarget `repoURL` (and optional `targetRevision`) across Argo CD manifests for forks/branches |
| `generate-traffic.sh` | Loop HTTP requests to Bookinfo `/productpage` to populate Kiali, Jaeger, and Grafana |
| `test-setup.sh` | Validate the entire setup (cluster, Istio, Argo CD sync/health, MetalLB, Bookinfo, optional observability) |

## bootstrap.sh

Idempotent bring-up. Lean profile is the default; existing Kind clusters are **reused** unless `--recreate` is passed (so re-running with `--with-observability` upgrades an existing lean cluster cleanly).

```bash
./bootstrap.sh
./bootstrap.sh --with-observability
./bootstrap.sh --recreate --with-observability
./bootstrap.sh --token ghp_xxxxxxxxxxxx          # private fork
```

Runs version check, Kind, `istioctl` install, Argo CD, MetalLB pool, Bookinfo wait, and optionally observability. Exits non-zero with pod/application diagnostics if a wait times out.

## init-argocd.sh

Installs Argo CD v3.6.4 with lean-profile resource caps, applies `infrastructure/argocd/project.yaml`, and applies the root Application. The public HTTPS repo needs no credentials; private forks can pass `--ssh-key` or `--token` (username defaults to `x-access-token`).

```bash
# Public HTTPS repo (no credentials)
./init-argocd.sh --skip-credentials
./init-argocd.sh --skip-credentials --with-observability

# Interactive mode (prompts for credentials)
./init-argocd.sh

# With GitHub token (optional --username / --repo-url)
./init-argocd.sh --token ghp_xxxxxxxxxxxx

# With SSH key
./init-argocd.sh --ssh-key ~/.ssh/id_ed25519
```

## get-argocd-password.sh

Retrieves the initial Argo CD admin password.

```bash
./get-argocd-password.sh
argocd login localhost:8081 --username admin --password "$(./get-argocd-password.sh --raw)" --insecure
```

## port-forward.sh

Port-forwards the Argo CD UI (checks local port availability first).

```bash
./port-forward.sh              # https://localhost:8081
./port-forward.sh --port 8444  # https://localhost:8444
# Bookinfo: http://localhost:30000/productpage (Kind NodePort; no extra forward)
```

## observability-ui.sh

Port-forwards observability UIs after verifying pods are `Ready` and local ports are free. Flags can be combined:

```bash
# Forward all UIs
./observability-ui.sh

# Forward one or more specific services
./observability-ui.sh --grafana --kiali
./observability-ui.sh --prometheus --jaeger --loki
```

### Access Points

| Service | URL | Description |
|---------|-----|-------------|
| Grafana | http://localhost:3000 | Dashboards & Loki logs (`admin`/`admin`) |
| Prometheus | http://localhost:9091 | Metrics queries (UI is `/query`) |
| Kiali | http://localhost:20001/kiali/ | Service mesh console (read-only) |
| Jaeger | http://localhost:16686/jaeger/ | Distributed tracing |
| Loki | http://localhost:3100/ready | Log aggregation API (use Grafana Explore) |

## configure-metallb.sh

Auto-detects the `kind` Podman or Docker network subnet (handling `/16`, `/20`, `/24`–`/26` CIDRs) and configures MetalLB's `IPAddressPool` and `L2Advertisement`.

```bash
./configure-metallb.sh
```

## configure-fork.sh

Updates `repoURL` (and optionally `targetRevision`) in `infrastructure/argocd/project.yaml`, `infrastructure/argocd/apps/*.yaml`, and `infrastructure/argocd/optional/observability-app.yaml` while leaving the MetalLB Helm chart repo untouched.

```bash
./configure-fork.sh --detect --dry-run
./configure-fork.sh https://github.com/your-org/kind-istio.git
./configure-fork.sh --detect --revision feature/my-lab
```

## generate-traffic.sh

Sends HTTP requests to Bookinfo `/productpage` and prints a summary including observed `reviews` versions (`v1`/`v2`/`v3`).

```bash
./generate-traffic.sh --count 30
./generate-traffic.sh --count 0 --delay 1   # continuous until Ctrl+C
```

## test-setup.sh

Validates the entire environment setup against context `kind-istio-learning`:

```bash
./test-setup.sh          # cluster, Ready pods, Argo CD Synced/Healthy, istioctl analyze
./test-setup.sh --full   # plus HTTP ingress and in-mesh mTLS checks
```
