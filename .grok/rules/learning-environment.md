# Learning environment

This repo is both the infrastructure definition and the GitOps source for a
local Kind cluster. It is meant to be created, used, and deleted often.

## Why these versions

Pin versions in the root `README.md` version matrix and keep that table
authoritative. Choose combinations that Istio officially supports — do not jump
to a newer Kubernetes just because Kind published a node image.

Current rationale (December 2026):

- Kind `v0.33.0` defaults to Kubernetes `v1.37.0`.
- Istio `1.32.x` officially supports Kubernetes 1.33–1.37.
- Argo CD `v3.6.x` is the current stable line.
- MetalLB `0.16.x` is the current stable Helm chart used for Kind LoadBalancer IPs.

If Istio's supported Kubernetes range lags Kind's default, stay on the newest
Kubernetes Istio lists as supported.

## Resources

Default is a **16 GB lean profile** (this Mac mini / a ~4 GiB Podman VM):

- Prefer Podman over Docker Desktop. `docker-compose` is not used.
- One Kind control-plane node (no worker)
- Istio `demo` profile with the egress gateway disabled
- Argo CD + Bookinfo + MetalLB
- Do **not** auto-deploy observability (Prometheus/Grafana/Kiali/Jaeger/Loki/Alloy). That stack is ~3.5 GiB and lives in `infrastructure/argocd/optional/`. Enable it only with `./scripts/bootstrap.sh --with-observability`. Host RAM is a hint, never an auto-select.

On a 32 GB host, give the Podman/Docker VM ~8–12 GiB if you use a VM, and pass
`--with-observability`. A Kind worker is optional and not part of bootstrap.

Rough memory (lean): Kind node ~1.5 GB, Istio (no egress) ~1.5 GB, Argo CD ~0.5 GB, Bookinfo ~0.5 GB.

On macOS, MetalLB IPs live on the Docker/Podman Linux VM bridge. They are
reachable from Kind nodes, not from the macOS host. Use `kubectl port-forward`
or the Kind host port mappings (`30000`/`8888` → NodePort 30000) for browser
access. On Linux, the MetalLB IP is reachable from the host.

## Bring-up order

1. `./scripts/bootstrap.sh` — lean profile (Kind, Istio, Argo CD, MetalLB, Bookinfo)
2. Add `--with-observability` when you want the full stack
3. Tear down with `./cluster/stop.sh --yes`

## Bookinfo

Polyglot demo used to teach Istio traffic management:

- `productpage` (Python) → `details` (Ruby) and `reviews` (Java)
- `reviews` v1: no ratings; v2: black stars; v3: red stars (v2/v3 call `ratings`)

Default VirtualService is round-robin across review versions. Bookinfo uses
STRICT mTLS. Traffic-shifting, canary (`overlays/reviews-90-10/`), header-based
A/B, fault injection, and mTLS checks are the intended exercises. Details live
in `apps/bookinfo/README.md`.

## Learning objectives

1. Kind cluster lifecycle
2. Istio traffic management and observability
3. Argo CD GitOps and the App of Apps pattern
4. Lab layout, documentation, and idempotent scripts
5. Multi-service polyglot patterns via Bookinfo

## Secrets

Never commit kubeconfigs, SSH keys, or tokens. The public HTTPS repo needs no
Argo CD credentials. Private forks can use `init-argocd.sh --ssh-key` or
`--token`.
