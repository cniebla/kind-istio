# Bookinfo Application

Istio's sample polyglot microservices application for demonstrating service mesh capabilities.

## Architecture

```
                         ┌─────────────────────┐
                         │   Istio Ingress     │
                         │     Gateway         │
                         │ (MetalLB LoadBalancer)│
                         └──────────┬──────────┘
                                    │
                                    ▼
                         ┌─────────────────────┐
                         │    productpage      │
                         │     (Python)        │
                         │        v1           │
                         └──────────┬──────────┘
                                    │
                    ┌───────────────┼───────────────┐
                    │               │               │
                    ▼               ▼               │
         ┌─────────────────┐ ┌─────────────────┐   │
         │     details     │ │     reviews     │   │
         │     (Ruby)      │ │     (Java)      │   │
         │       v1        │ │   v1 / v2 / v3  │   │
         └─────────────────┘ └────────┬────────┘   │
                                      │            │
                                      ▼            │
                             ┌─────────────────┐   │
                             │     ratings     │◄──┘
                             │    (Node.js)    │
                             │       v1        │
                             └─────────────────┘
```

## Services

| Service | Language | Port | Versions | Description |
|---------|----------|------|----------|-------------|
| productpage | Python | 9080 | v1 | Main UI, orchestrates calls |
| details | Ruby | 9080 | v1 | Book details (ISBN, pages) |
| reviews | Java | 9080 | v1, v2, v3 | Book reviews |
| ratings | Node.js | 9080 | v1 | Star ratings |

### Reviews Versions

| Version | Behavior | Visual |
|---------|----------|--------|
| v1 | No ratings | No stars displayed |
| v2 | Calls ratings service | Black stars ★★★★★ |
| v3 | Calls ratings service | Red stars ★★★★★ |

## Files

| File | Description |
|------|-------------|
| `kustomization.yaml` | Root Kustomize entry point referencing `base/` |
| `base/namespace.yaml` | Namespace with `istio-injection: enabled` |
| `base/bookinfo.yaml` | All deployments (with health probes and securityContext), services, and service accounts |
| `base/gateway.yaml` | Istio `networking.istio.io/v1` Gateway for external access |
| `base/virtualservice.yaml` | Istio `networking.istio.io/v1` VirtualServices for traffic routing |
| `base/destination-rules.yaml` | Istio `networking.istio.io/v1` DestinationRules (subsets + `ISTIO_MUTUAL`) |
| `base/peer-authentication.yaml` | STRICT mTLS in the bookinfo namespace |
| `overlays/reviews-90-10/` | Kustomize overlay shifting `reviews` to 90% v1 / 10% v2 |

## Deployment

### Via ArgoCD (Recommended)

The application is deployed by Argo CD from Git `HEAD` after bootstrap (or a push).

```bash
# Check application status
kubectl get applications -n argocd

# Force sync if needed
argocd app sync bookinfo
```

### Manual Deployment

```bash
# Includes PeerAuthentication (STRICT mTLS)
kubectl apply -k apps/bookinfo

kubectl get pods -n bookinfo -w   # 2/2 = sidecar injected
```

## mTLS

The `bookinfo` namespace uses **STRICT** mTLS (`peer-authentication.yaml`) and
DestinationRules set `tls.mode: ISTIO_MUTUAL`. Ingress in `istio-system` stays
on the mesh default (PERMISSIVE) and still uses mTLS when calling Bookinfo.

Verify:

```bash
kubectl get peerauthentication -n bookinfo
istioctl authn tls-check -n bookinfo \
  "$(kubectl get pod -n bookinfo -l app=productpage -o jsonpath='{.items[0].metadata.name}')".bookinfo
```

Do **not** `curl` from the `istio-proxy` container to another service. That
bypasses outbound interception and fails under STRICT. Use the app container
or hit the ingress:

```bash
# App container (Python; no curl in the image)
kubectl exec -n bookinfo deploy/productpage-v1 -c productpage -- \
  python -c 'import urllib.request; print(urllib.request.urlopen("http://details:9080/details/0", timeout=5).read())'

curl -s -o /dev/null -w "%{http_code}\n" http://localhost:30000/productpage
```

## Accessing the Application

Prefer the Kind NodePort (macOS or Linux):

```bash
# http://localhost:30000/productpage
# http://localhost:8888/productpage   (same NodePort)
```

On Linux the MetalLB IP is also reachable:

```bash
export GW=$(kubectl get svc istio-ingressgateway -n istio-system \
  -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo "http://$GW/productpage"
```

Refresh multiple times to see different reviews versions (round-robin by default).

## Traffic Management Examples

Default `reviews` VirtualService is round-robin v1/v2/v3. Argo CD `selfHeal`
reverts live `kubectl apply` unless you commit and push (or disable selfHeal).

Ready-made canary Kustomize overlay: `overlays/reviews-90-10/` (90% v1 / 10% v2). See `overlays/reviews-90-10/README.md` for both the GitOps workflow and pausing `selfHeal` for live experiments:

```bash
kubectl kustomize apps/bookinfo/overlays/reviews-90-10
```

### Route All Traffic to v1 (No Ratings)

Edit `virtualservice.yaml` and update the reviews VirtualService:

```yaml
spec:
  hosts:
    - reviews
  http:
    - route:
        - destination:
            host: reviews
            subset: v1
```

### 50/50 Split Between v2 and v3

```yaml
spec:
  hosts:
    - reviews
  http:
    - route:
        - destination:
            host: reviews
            subset: v2
          weight: 50
        - destination:
            host: reviews
            subset: v3
          weight: 50
```

### Canary Release (90/10 Split)

```yaml
spec:
  hosts:
    - reviews
  http:
    - route:
        - destination:
            host: reviews
            subset: v1
          weight: 90
        - destination:
            host: reviews
            subset: v3
          weight: 10
```

### A/B Testing (Route by User Header)

```yaml
spec:
  hosts:
    - reviews
  http:
    - match:
        - headers:
            end-user:
              exact: jason
      route:
        - destination:
            host: reviews
            subset: v3
    - route:
        - destination:
            host: reviews
            subset: v1
```

Test with: Login as "jason" on the productpage to see v3 (red stars).

### Fault Injection (Add Delay)

```yaml
spec:
  hosts:
    - ratings
  http:
    - fault:
        delay:
          percentage:
            value: 100
          fixedDelay: 7s
      route:
        - destination:
            host: ratings
            subset: v1
```

### Fault Injection (Return Error)

```yaml
spec:
  hosts:
    - ratings
  http:
    - fault:
        abort:
          percentage:
            value: 100
          httpStatus: 500
      route:
        - destination:
            host: ratings
            subset: v1
```

## Verification Commands

```bash
# Check all pods are running (should show 2/2 for sidecar)
kubectl get pods -n bookinfo

# Check services
kubectl get svc -n bookinfo

# Check Istio configuration
istioctl analyze -n bookinfo

# Test internal connectivity (app container, not istio-proxy)
kubectl exec -n bookinfo deploy/productpage-v1 -c productpage -- \
  python -c 'import urllib.request; print(urllib.request.urlopen("http://details:9080/details/0", timeout=5).read()[:200])'

# Check proxy status
istioctl proxy-status

# View Envoy routes
istioctl proxy-config routes deploy/productpage-v1 -n bookinfo
```

## Observability

### View Access Logs

```bash
# Productpage logs
kubectl logs -n bookinfo -l app=productpage -c istio-proxy -f

# Ingress gateway logs
kubectl logs -n istio-system -l app=istio-ingressgateway -f
```

### Tracing / metrics (full profile only)

```bash
./scripts/generate-traffic.sh --count 30   # populate Kiali, Jaeger, and Grafana
./scripts/observability-ui.sh
# Kiali:  http://localhost:20001/kiali/
# Jaeger: http://localhost:16686/jaeger/
# Grafana Mesh dashboard: generate traffic first or the last-1m graph is empty
```

## Resource Usage

Configured in `base/bookinfo.yaml` for the local Kind learning environment:

| Deployment | Count | CPU Request / Limit | Memory Request / Limit |
|------------|-------|---------------------|------------------------|
| `details-v1`, `ratings-v1` | 2 | `10m` / `100m` | `64Mi` / `128Mi` |
| `reviews-v1/v2/v3`, `productpage-v1` | 4 | `100m` / `500m` | `256Mi` / `512Mi` |
| Istio sidecar (`istio-proxy`, per pod) | 6 | `50m` / `200m` | `64Mi` / `256Mi` |

Total requests across all 6 pods: `420m` CPU / `1,152Mi` memory for app containers + `300m` CPU / `384Mi` memory for sidecars (~`1,536Mi` total requests).

## Cleanup

```bash
# Delete the namespace (removes everything)
kubectl delete namespace bookinfo

# Or delete via ArgoCD
argocd app delete bookinfo
```

## Troubleshooting

### Pods Stuck at 1/2 Ready

Sidecar not injecting. Check:

```bash
# Verify namespace label
kubectl get namespace bookinfo -L istio-injection

# Should show: istio-injection=enabled
# If not:
kubectl label namespace bookinfo istio-injection=enabled --overwrite
kubectl rollout restart deployment -n bookinfo
```

### 503 Service Unavailable

```bash
# Check if pods are running
kubectl get pods -n bookinfo

# Check Envoy configuration
istioctl analyze -n bookinfo

# Check destination rules exist
kubectl get destinationrules -n bookinfo
```

### Gateway Not Working

```bash
# Check gateway is created
kubectl get gateway -n bookinfo

# Check the ingress gateway has an external IP (should not be <pending>)
kubectl get svc istio-ingressgateway -n istio-system

# If EXTERNAL-IP is <pending>, MetalLB may not be configured:
kubectl get pods -n metallb-system
./scripts/configure-metallb.sh

# Check ingress gateway pods and logs
kubectl get pods -n istio-system -l app=istio-ingressgateway
kubectl logs -n istio-system -l app=istio-ingressgateway
```
