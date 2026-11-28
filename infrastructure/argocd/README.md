# ArgoCD GitOps Controller

Argo CD v3.5.0 installation and configuration for GitOps-based deployments.

## Files

| File | Description |
|------|-------------|
| `namespace.yaml` | ArgoCD namespace definition |
| `install.yaml` | Installation info (actual manifest fetched from GitHub) |
| `project.yaml` | Scoped `kind-istio` AppProject (repos, namespaces, and cluster-scoped allowlist) |
| `apps/root-app.yaml` | Root Application (App of Apps) |
| `apps/istio-telemetry-app.yaml` | Mesh Telemetry CR (tracing provider) |
| `apps/metallb-app.yaml` | MetalLB Helm chart, L2 only (sync wave 0) |
| `apps/metallb-config-app.yaml` | MetalLB IP pool (sync wave 1) |
| `apps/bookinfo-app.yaml` | Bookinfo |
| `optional/observability-app.yaml` | Observability (not in App of Apps; `--with-observability`) |

## Quick Start

Bring-up is `./scripts/bootstrap.sh`. To install Argo CD alone:

```bash
./scripts/init-argocd.sh --skip-credentials
./scripts/init-argocd.sh --skip-credentials --with-observability

# Get admin password
./scripts/get-argocd-password.sh

# Access UI
./scripts/port-forward.sh
# Open https://localhost:8081
```

## Installation Details

The `init-argocd.sh` script (pinned to `--context kind-istio-learning`):

1. Creates the `argocd` namespace
2. Installs Argo CD v3.5.0 (server-side apply)
3. Applies lean-profile CPU/memory limits to Argo CD workloads and scales unused `argocd-dex-server` / `argocd-notifications-controller` to `0`
4. Waits for all pods to be ready
5. Skips repo credentials on the public HTTPS repo (`--skip-credentials`)
6. Applies the scoped `kind-istio` `AppProject` (`project.yaml`) and root Application
7. Optionally applies `optional/observability-app.yaml` (`--with-observability`)

### Manual Installation

```bash
# Create namespace
kubectl apply -f infrastructure/argocd/namespace.yaml

# Install ArgoCD (server-side apply: ApplicationSet CRD exceeds kubectl annotation size)
kubectl apply --server-side --force-conflicts -n argocd \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.5.0/manifests/install.yaml

# Wait for pods
kubectl wait --for=condition=Ready pods --all -n argocd --timeout=300s
```

## Repository Authentication

This repository is public on HTTPS — ArgoCD can sync without credentials. Use `./scripts/init-argocd.sh --skip-credentials`, or select **"Skip"** at the interactive prompt.

Credentials are only needed if you switch to a private fork or SSH-based access. If you forked this repo, run `./scripts/configure-fork.sh --detect` first so all Application manifests and `project.yaml` point to your fork.

### Option 1: SSH Key

```bash
# Using init script (ensure manifests use git@github.com:... URLs)
./scripts/init-argocd.sh --ssh-key ~/.ssh/id_ed25519

# Or manually
kubectl --context kind-istio-learning create secret generic repo-creds \
  -n argocd \
  --from-file=sshPrivateKey=~/.ssh/id_ed25519 \
  --from-literal=url=git@github.com:cniebla/kind-istio.git \
  --from-literal=type=git

kubectl --context kind-istio-learning label secret repo-creds -n argocd \
  argocd.argoproj.io/secret-type=repository
```

### Option 2: GitHub Token (Recommended for Private HTTPS Forks)

```bash
# Using init script (defaults username to x-access-token)
./scripts/init-argocd.sh --token ghp_xxxxxxxxxxxx

# Or manually
kubectl --context kind-istio-learning create secret generic repo-creds \
  -n argocd \
  --from-literal=url=https://github.com/cniebla/kind-istio.git \
  --from-literal=username=x-access-token \
  --from-literal=password=<github-pat> \
  --from-literal=type=git

kubectl --context kind-istio-learning label secret repo-creds -n argocd \
  argocd.argoproj.io/secret-type=repository
```

## App of Apps Pattern

This project uses the App of Apps pattern for managing deployments:

```
root-app (infrastructure/argocd/apps/)
├── root-app.yaml              → this directory (self-referential)
├── istio-telemetry-app.yaml   → mesh Telemetry CR
├── metallb-app.yaml           → MetalLB Helm, L2 (wave 0)
├── metallb-config-app.yaml    → IP pool (wave 1)
└── bookinfo-app.yaml          → apps/bookinfo/

optional/observability-app.yaml  → not in this directory; bootstrap --with-observability
```

Istio itself is **not** an Application (see `infrastructure/README.md`).

### How It Works

1. `root-app` points to `infrastructure/argocd/apps/` directory
2. Any Application YAML in that directory is automatically deployed
3. Each Application points to its own path (e.g., `apps/bookinfo/`)
4. Changes to Git automatically sync to the cluster

### Adding New Applications

1. Create manifests in `apps/<app-name>/`
2. Create `infrastructure/argocd/apps/<app-name>-app.yaml`:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: <app-name>
  namespace: argocd
  labels:
    app.kubernetes.io/name: <app-name>
    app.kubernetes.io/part-of: kind-istio
    app.kubernetes.io/managed-by: argocd
  finalizers:
    - resources-finalizer.argocd.argoproj.io
spec:
  project: kind-istio
  source:
    repoURL: https://github.com/cniebla/kind-istio.git
    targetRevision: HEAD
    path: apps/<app-name>
  destination:
    server: https://kubernetes.default.svc
    namespace: <app-namespace>
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
```

3. Commit and push - ArgoCD will auto-deploy!

## Accessing the UI

### Port Forward (Development)

```bash
# Using helper script
./scripts/port-forward.sh

# Or directly
kubectl port-forward svc/argocd-server -n argocd 8081:443
```

Then open: https://localhost:8081

### Credentials

```bash
# Get initial admin password
./scripts/get-argocd-password.sh

# Or manually
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
```

- **Username:** `admin`
- **Password:** (from command above)

## ArgoCD CLI

```bash
# Install CLI on macOS (Homebrew)
brew install argocd

# Install CLI on Linux (amd64)
curl -sSL -o argocd https://github.com/argoproj/argo-cd/releases/download/v3.5.0/argocd-linux-amd64
chmod +x argocd && sudo mv argocd /usr/local/bin/

# Login (with port-forward running; keeps password out of shell history)
argocd login localhost:8081 --username admin --password "$(./scripts/get-argocd-password.sh --raw)" --insecure

# List applications
argocd app list

# Sync an application
argocd app sync bookinfo

# Get application details
argocd app get bookinfo
```

## Useful Commands

```bash
# List all applications
kubectl get applications -n argocd

# Describe an application
kubectl describe application bookinfo -n argocd

# Check sync status
kubectl get applications -n argocd -o wide

# Force refresh from Git
argocd app refresh root

# Manual sync
argocd app sync bookinfo

# View application logs
argocd app logs bookinfo
```

## Sync Policies

Applications are configured with:

| Policy | Value | Description |
|--------|-------|-------------|
| `automated.prune` | `true` | Delete resources removed from Git |
| `automated.selfHeal` | `true` | Revert manual changes to match Git |
| `CreateNamespace` | `true` | Create namespace if missing |

## Troubleshooting

### Application Not Syncing

```bash
# Check application status
kubectl describe application <app-name> -n argocd

# Check ArgoCD server logs
kubectl logs -n argocd -l app.kubernetes.io/name=argocd-server

# Verify repository connection
argocd repo list
```

### Repository Access Issues

```bash
# Check repo credentials secret
kubectl get secret repo-creds -n argocd -o yaml

# Test SSH connection (if using SSH)
ssh -T git@github.com

# Verify secret is labeled correctly
kubectl get secrets -n argocd -l argocd.argoproj.io/secret-type=repository
```

### Pods Not Starting

```bash
# Check all ArgoCD pods
kubectl get pods -n argocd

# Check events
kubectl get events -n argocd --sort-by='.lastTimestamp'

# Check specific pod logs
kubectl logs -n argocd <pod-name>
```

## Uninstall

```bash
# Delete all applications first
kubectl delete applications --all -n argocd

# Delete ArgoCD
kubectl delete -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.5.0/manifests/install.yaml

# Delete namespace
kubectl delete namespace argocd
```
