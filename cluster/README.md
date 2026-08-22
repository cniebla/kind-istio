# Cluster Configuration

Kind cluster configuration and lifecycle scripts. Application and platform
content does not belong here.

Lab bring-up is `./scripts/bootstrap.sh` in the repo root. Use these scripts
directly only when you want Kind without the rest of the stack.

## Files

| File | Description |
|------|-------------|
| `kind-config.yaml` | Kind cluster (1 control-plane; Kubernetes v1.36.1) |
| `start.sh` | Create the cluster (`--yes` to recreate without a prompt) |
| `stop.sh` | Delete the cluster (`--yes` to skip the prompt) |
| `status.sh` | Show cluster status and node info |

## Cluster Specifications

- **Name**: `istio-learning`
- **Kubernetes Version**: v1.36.1
- **Nodes**: 1 control-plane (a worker is optional and not part of bootstrap)
- **Port mappings**: host `30000`/`8888` → NodePort 30000 (HTTP); host `30001`/`8443` → NodePort 30001 (HTTPS)

## Usage

```bash
./start.sh          # create (prompt if the cluster already exists)
./start.sh --yes    # delete and recreate if present
./status.sh
./stop.sh --yes
```

## Port Mappings

| Host Port | Container Port | Purpose |
|-----------|----------------|---------|
| 30000 / 8888 | 30000 | HTTP NodePort of `istio-ingressgateway` |
| 30001 / 8443 | 30001 | HTTPS NodePort of `istio-ingressgateway` |

The Istio ingress gateway is `type: LoadBalancer`. MetalLB assigns an IP on the
Docker/Podman bridge (for example `172.18.255.200`). That IP is reachable from
the Linux host and from Kind nodes. It is **not** reachable from a macOS host;
use http://localhost:30000/productpage (or :8888).

## Troubleshooting

```bash
kind get nodes --name istio-learning
kind export logs --name istio-learning ./cluster-logs
kubectl get nodes -o wide
kubectl get pods -n kube-system
```
