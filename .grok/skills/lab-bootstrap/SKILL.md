---
name: lab-bootstrap
description: Bring up or tear down the Kind + Istio + Argo CD lab. Use when the user asks to start, create, bootstrap, recreate, or stop the cluster, install Istio or Argo CD, configure MetalLB, or run /lab-bootstrap.
---

# Lab bootstrap

Use the scripts in this repo. Do not invent a parallel install path.

## Prerequisites

Confirm these are on `PATH` and match the version matrix in `README.md`:

- Docker (or another Kind-supported runtime) running
- `kind`, `kubectl`, `istioctl`

## Create or replace the cluster

```bash
./cluster/start.sh
```

The script is interactive if `istio-learning` already exists. To force a clean
cluster, delete first with `./cluster/stop.sh`.

## Install the platform (order matters)

```bash
istioctl install -f infrastructure/istio/istio-operator.yaml -y
istioctl proxy-status
kubectl get pods -n istio-system
```

Then initialize Argo CD. This repository is public HTTPS — choose **Skip** at
the credentials prompt unless the user is using a private fork:

```bash
./scripts/init-argocd.sh
```

Wait until Argo CD applications exist and MetalLB pods are running, then:

```bash
./scripts/configure-metallb.sh
kubectl get svc istio-ingressgateway -n istio-system
```

Argo CD syncs MetalLB, Bookinfo, and observability from `HEAD` of
`https://github.com/cniebla/kind-istio.git`. Local uncommitted changes are not
visible to Argo CD until they are pushed.

## Access

- Bookinfo (macOS host): `kubectl port-forward svc/istio-ingressgateway -n istio-system 8888:80` then http://localhost:8888/productpage
- Argo CD UI: `./scripts/port-forward.sh` then https://localhost:8081
- Admin password: `./scripts/get-argocd-password.sh`
- Observability UIs: `./scripts/observability-ui.sh`

## Tear down

```bash
./cluster/stop.sh
```

## After bring-up

Run the `lab-validate` skill (or `./scripts/test-setup.sh`) before declaring
the environment ready.
