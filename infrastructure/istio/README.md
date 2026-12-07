# Istio Service Mesh

Istio v1.32.1 installation and configuration for Kind cluster.

Istio is installed with **`istioctl`**, not Argo CD, so the sidecar injection
webhook exists before Bookinfo pods are created. Do not wrap
`istio-operator.yaml` in an Application.

Bring-up: `./scripts/bootstrap.sh` in the repo root.

## Files

| File | Description |
|------|-------------|
| `istio-operator.yaml` | IstioOperator (demo profile, no egress; `istioctl install`) |
| `telemetry.yaml` | Mesh-wide tracing (provider `jaeger` → `zipkin.observability`) |
| `kustomization.yaml` | Argo CD `istio-telemetry` syncs this directory (Telemetry CR only) |

## Prerequisites

Ensure istioctl is installed:

```bash
# Check version
istioctl version

# If not installed:
curl -L https://istio.io/downloadIstio | ISTIO_VERSION=1.32.1 sh -
sudo mv istio-1.32.1/bin/istioctl /usr/local/bin/
```

## Installation

Prefer `./scripts/bootstrap.sh`. To install Istio alone on an existing cluster:

```bash
# 1. Install Istio using the operator manifest
istioctl install -f infrastructure/istio/istio-operator.yaml -y
kubectl apply -f infrastructure/istio/telemetry.yaml

# 2. Verify control plane is responding
istioctl proxy-status

# 3. Check Istio pods are running
kubectl get pods -n istio-system

# 4. Analyze configuration (optional)
istioctl analyze -n istio-system
```

### Expected Pods

After installation, you should see:

```
NAME                                    READY   STATUS
istio-ingressgateway-xxxxxxxxx-xxxxx    1/1     Running
istiod-xxxxxxxxx-xxxxx                  1/1     Running
```

The egress gateway is disabled in `istio-operator.yaml` to save RAM.

## Profile: Demo

Using the `demo` profile optimized for learning:

| Component | Purpose | Resource Limits |
|-----------|---------|-----------------|
| Istiod | Control plane | 500m CPU, 512Mi memory |
| Ingress Gateway | External traffic entry | 500m CPU, 256Mi memory |
| Egress Gateway | Disabled (not needed for Bookinfo labs) | — |
| Sidecar Proxy | Per-pod proxy | 200m CPU, 256Mi memory |

### Features Enabled

- Access logging to stdout (all requests logged)
- Tracing via the Telemetry API (`telemetry.yaml`): 100% sampling to provider `jaeger` (Zipkin on `zipkin.observability:9411`). On the lean profile the collector is absent and Envoy drops spans.
- Outbound traffic: ALLOW_ANY mode

## Enable Sidecar Injection

Label namespaces for automatic sidecar injection:

```bash
# Enable for a namespace
kubectl label namespace <namespace> istio-injection=enabled

# Verify label
kubectl get namespace -L istio-injection
```

## Accessing Services via Ingress

The ingress gateway uses `type: LoadBalancer`. MetalLB assigns it an external IP from the Docker bridge network.

```bash
# Get the external IP
kubectl get svc istio-ingressgateway -n istio-system

# Example output:
# NAME                   TYPE           CLUSTER-IP      EXTERNAL-IP      PORT(S)
# istio-ingressgateway   LoadBalancer   10.96.x.x       172.18.255.200   80.../443...
```

Traffic flow: `client -> MetalLB IP (L2 ARP) -> IngressGateway pod -> service mesh`

HTTP NodePort is pinned to `30000` (HTTPS `30001`) so Kind extraPortMappings work:

```bash
# Linux: MetalLB IP
curl http://$(kubectl get svc istio-ingressgateway -n istio-system -o jsonpath='{.status.loadBalancer.ingress[0].ip}')/productpage

# Host mapping (macOS or Linux)
curl http://localhost:30000/productpage
```

## Configuration Details

### istio-operator.yaml

Key configurations:

```yaml
accessLogFile: /dev/stdout

extensionProviders:
  - name: jaeger
    zipkin:
      service: zipkin.observability.svc.cluster.local
      port: 9411

service:
  type: LoadBalancer
  # HTTP NodePort 30000 / HTTPS 30001 (Kind extraPortMappings)
```

## Useful Commands

```bash
# Check proxy status (all sidecars)
istioctl proxy-status

# Analyze configuration issues
istioctl analyze

# Analyze specific namespace
istioctl analyze -n bookinfo

# View Envoy routes for a pod
istioctl proxy-config routes deploy/productpage-v1 -n bookinfo

# View Envoy clusters
istioctl proxy-config clusters deploy/productpage-v1 -n bookinfo

# View Envoy listeners
istioctl proxy-config listeners deploy/productpage-v1 -n bookinfo

# Debug sidecar injection
istioctl analyze -n <namespace>
```

## Observability Dashboards

Addons are **not** installed with the demo profile here. They live in
`infrastructure/observability` and deploy only with
`./scripts/bootstrap.sh --with-observability`. Then:

```bash
./scripts/observability-ui.sh
```

Do not use `istioctl dashboard *` for this lab; those look in `istio-system`,
and the UIs run in `observability`.

## Troubleshooting

```bash
# Check ingress gateway logs
kubectl logs -n istio-system -l app=istio-ingressgateway -f

# Check istiod logs
kubectl logs -n istio-system -l app=istiod -f

# Verify mTLS is working
istioctl authn tls-check <pod-name>.<namespace>

# Check if sidecar is injected (should show 2/2)
kubectl get pods -n <namespace>

# Force sidecar injection restart
kubectl rollout restart deployment -n <namespace>
```

## Uninstall

```bash
# Remove Istio
istioctl uninstall --purge -y

# Remove namespace
kubectl delete namespace istio-system
```
