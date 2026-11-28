# MetalLB - Load Balancer for kind

MetalLB provides `LoadBalancer` service support for the kind cluster. Without it, services of type `LoadBalancer` stay in `<pending>` forever because kind has no cloud provider to allocate IPs.

## How It Works

MetalLB operates in **L2 mode** for this environment:
1. The **controller** watches for `LoadBalancer` services and assigns IPs from the pool
2. The **speaker** announces the assigned IP via ARP on the Docker bridge network
3. Services get a real external IP reachable from within the Docker network

## Components

| File | Description |
|------|-------------|
| `ip-address-pool.yaml` | `IPAddressPool` + `L2Advertisement` (default range: `172.18.255.200-172.18.255.250`) |
| `kustomization.yaml` | Kustomize config for ArgoCD |

## ArgoCD Applications

MetalLB is split into two ArgoCD apps to handle CRD ordering:

| App | Source | Sync Wave | Purpose |
|-----|--------|-----------|---------|
| `metallb` | Helm chart `0.16.1` | 0 | Installs controller, speaker, CRDs |
| `metallb-config` | `infrastructure/metallb/` | 1 | Applies `IPAddressPool` and `L2Advertisement` |

The sync wave ordering ensures CRDs exist before pool config is applied.

## IP Address Pool

The default pool (`172.18.255.200-172.18.255.250`) works for Kind setups on a `172.18.0.0/16` subnet. On Podman (often a `/24` such as `10.89.0.0/24`) or custom Docker subnets, run the CIDR-aware auto-configure script (also invoked automatically by `./scripts/bootstrap.sh`):

```bash
./scripts/configure-metallb.sh
```

The script detects the `kind` Podman or Docker network subnet, calculates a valid upper IP range for `/16`, `/20`, `/24`–`/26` prefixes, and applies it live. The `metallb-config` Application ignores `/spec/addresses` so Argo CD `selfHeal` does not overwrite a detected range. Helm installs **L2 only** (`frrk8s.enabled: false`); expect a controller pod and a speaker pod.

### Checking Your Subnet

```bash
# Podman (netavark)
podman network inspect kind --format '{{range .Subnets}}{{println .Subnet}}{{end}}'

# Docker
docker network inspect kind --format '{{range .IPAM.Config}}{{println .Subnet}}{{end}}'
```

## Verifying MetalLB

```bash
# Check MetalLB pods
kubectl get pods -n metallb-system

# Check the IP pool
kubectl get ipaddresspool -n metallb-system

# Verify a LoadBalancer service gets an IP
kubectl get svc --all-namespaces | grep LoadBalancer
```

## Using LoadBalancer Services

Any service set to `type: LoadBalancer` will now get an external IP:

```yaml
spec:
  type: LoadBalancer  # Gets an IP from MetalLB pool
```

### Istio Ingress Gateway

The gateway is already `type: LoadBalancer`. MetalLB assigns an IP from `kind-pool` (for example `172.18.255.200` on `172.18.0.0/16` or `10.89.0.200` on `10.89.0.0/24`). Kind also pins NodePorts `30000`/`30001` so `http://localhost:30000/productpage` works when the MetalLB IP is not routable from the host (macOS).

> **Note for macOS**: MetalLB IPs live inside the Podman/Docker VM network. Use the Kind NodePort mappings (`http://localhost:30000/productpage`) or `kubectl port-forward` for host access.

## Troubleshooting

```bash
# Controller logs
kubectl logs -n metallb-system -l app=metallb,component=controller

# Speaker logs
kubectl logs -n metallb-system -l app=metallb,component=speaker

# Check L2 advertisement
kubectl get l2advertisement -n metallb-system
```
