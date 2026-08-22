# kind-istio

Local Kind + Istio + ArgoCD environment for ephemeral experiments and teaching.
Grok is the only AI coding agent for this repository.

## Principles

1. **Everything as Code**: All configurations must be version-controlled.
2. **GitOps First**: Changes flow through Git; ArgoCD syncs them to the cluster.
3. **Documentation**: Every directory with YAML files needs a `README.md`.
4. **Idempotency**: Scripts must be safe to run more than once.

Do not copy READMEs into this file. Follow the directory READMEs and the version
matrix in the root `README.md`. Additional lab context lives in
`.grok/rules/`.

## File naming

| Type | Convention | Example |
|------|------------|---------|
| Kubernetes manifests | kebab-case | `my-deployment.yaml` |
| Shell scripts | kebab-case | `init-argocd.sh` |
| Directories | kebab-case | `demo-app/` |
| ConfigMaps/Secrets | component-suffix | `argocd-cm.yaml` |

## YAML style

- Explicit `apiVersion` and 2-space indentation.
- Always set `metadata.namespace` on namespaced resources.
- Comment only non-obvious configuration.

Required labels on resources:

- `app.kubernetes.io/name`: resource name
- `app.kubernetes.io/part-of`: `kind-istio`
- `app.kubernetes.io/managed-by`: `argocd` (for ArgoCD-managed resources)

## Shell scripts

```bash
#!/usr/bin/env bash
# Description: Brief description of what this script does
# Usage: ./script-name.sh [options]

set -euo pipefail

readonly CLUSTER_NAME="istio-learning"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

check_prerequisites() {
    command -v kind >/dev/null 2>&1 || { echo "kind is required"; exit 1; }
}

main() {
    check_prerequisites
}

main "$@"
```

Scripts must be executable (`chmod +x`) and include usage comments.

## Directory roles

- `/cluster`: Kind configuration and cluster lifecycle only. No application content.
- `/infrastructure`: Platform components (Istio, ArgoCD, MetalLB, observability). One subdirectory per component. Installation order is in `infrastructure/README.md`.
- `/apps`: Application workloads only. Each app owns its Kubernetes and Istio resources. ArgoCD Application manifests live in `/infrastructure/argocd/apps/`.
- `/scripts`: Helper scripts that span components. `bootstrap.sh` is the idempotent bring-up (`--with-observability` for the full stack).

## Git

Commit messages:

```
<type>: <short description>

[optional body]

Types:
- feat: New feature or component
- fix: Bug fix
- docs: Documentation only
- refactor: Code change that neither fixes nor adds
- chore: Maintenance tasks
```

End every commit message with this trailer (a blank line before it):

```
Co-authored-by: Grok <noreply@x.ai>
```

Prefer `git commit --trailer "Co-authored-by: Grok <noreply@x.ai>"`. The repo hook
`.githooks/prepare-commit-msg` appends it if missing. This clone uses
`core.hooksPath=.githooks`. After a fresh clone run:

```bash
git config core.hooksPath .githooks
```

Do not add the trailer again on `git commit --amend` if it is already present.
Push does not change commit messages; the trailer must be on the commit.

Optional branches: `main` is what ArgoCD syncs; use `feature/*` for work in progress.

## ArgoCD

Use the App of Apps pattern. New apps:

1. Put manifests in `apps/<app-name>/` (or `infrastructure/<component>/` for platform).
2. Add `infrastructure/argocd/apps/<app-name>-app.yaml`.
3. Commit and push; ArgoCD deploys from `HEAD`.

Application template:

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
  project: default
  source:
    repoURL: https://github.com/cniebla/kind-istio.git
    targetRevision: HEAD
    path: <path-to-manifests>
  destination:
    server: https://kubernetes.default.svc
    namespace: <target-namespace>
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions:
      - CreateNamespace=true
```

The repository is public over HTTPS. ArgoCD does not need credentials unless
someone uses a private fork or SSH. Prefer HTTPS in new Application manifests.

## Istio

Enable sidecar injection per namespace:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: my-app
  labels:
    istio-injection: enabled
```

Name VirtualServices after the service (`my-service-vs.yaml`). Include hosts and routing rules.

## Security

Never commit SSH private keys, GitHub tokens/PATs, plaintext passwords, or kubeconfig files.

For this lab, create Kubernetes Secrets by hand. Do not add sealed-secrets or an
external secret manager unless the user asks for that lesson.

## Testing a change

Before considering work complete:

- Manifests apply without errors
- Resources reach Ready/Running
- Scripts succeed on a fresh cluster
- README files match the current state

Use `./scripts/test-setup.sh` (add `--full` for HTTP checks). Bring-up is
`./scripts/bootstrap.sh`. Workflows are also captured as project skills.

## Troubleshooting

### Kind

```bash
kind get nodes --name istio-learning
kind export logs --name istio-learning
./scripts/bootstrap.sh --recreate
```

### Istio

```bash
istioctl proxy-status
istioctl analyze
kubectl get pods -n istio-system
```

### ArgoCD

```bash
kubectl get applications -n argocd
kubectl describe application <name> -n argocd
argocd app refresh <name>
```
