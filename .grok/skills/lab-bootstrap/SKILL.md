---
name: lab-bootstrap
description: Bring up or tear down the Kind + Istio + Argo CD lab. Use when the user asks to start, create, bootstrap, recreate, or stop the cluster, install Istio or Argo CD, configure MetalLB, or run /lab-bootstrap.
---

# Lab bootstrap

Use the scripts in this repo. Do not invent a parallel install path.
Istio is installed with `istioctl` (not an Argo CD Application) so the
injection webhook exists before Bookinfo pods are created.

## Prerequisites

Confirm these are on `PATH` and match the version matrix in `README.md`:

- Docker (or another Kind-supported runtime) running
- `kind`, `kubectl`, `istioctl`

## Create or replace the cluster

```bash
./scripts/check-versions.sh
./scripts/bootstrap.sh                          # lean (default)
./scripts/bootstrap.sh --with-observability     # full stack
./scripts/bootstrap.sh --recreate --with-observability
```

`./cluster/start.sh` is interactive if `istio-learning` already exists. Use
`--yes` or `./cluster/stop.sh --yes` for non-interactive delete.

Observability is **never** auto-enabled from RAM. Host/VM memory is printed as
a hint only.

Argo CD syncs MetalLB, Bookinfo, and mesh Telemetry from `HEAD` of
`https://github.com/cniebla/kind-istio.git`. Local uncommitted changes are not
visible to Argo CD until they are pushed. The optional observability Application
is applied only with `--with-observability`.

## Access

- Bookinfo: http://localhost:30000/productpage (Kind NodePort mapping), or the MetalLB IP on Linux
- Argo CD UI: `./scripts/port-forward.sh` then https://localhost:8081
- Admin password: `./scripts/get-argocd-password.sh`
- Observability UIs: `./scripts/observability-ui.sh`

## Tear down

```bash
./cluster/stop.sh --yes
```

## After bring-up

Run the `lab-validate` skill (or `./scripts/test-setup.sh`) before declaring
the environment ready.
