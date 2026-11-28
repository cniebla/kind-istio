#!/usr/bin/env bash
# Description: Test and validate the Kind + Istio + Argo CD setup
# Usage: ./test-setup.sh [--full]

set -uo pipefail
# Note: Not using -e as we want to continue testing even when some checks fail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/container-runtime.sh
source "${SCRIPT_DIR}/lib/container-runtime.sh"

# Counters
PASSED=0
FAILED=0
SKIPPED=0
WARNED=0

FULL_TEST=false
CLUSTER_REACHABLE=false

log_section() {
    echo ""
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BLUE}  $1${NC}"
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

test_pass() {
    echo -e "  ${GREEN}✓${NC} $1"
    PASSED=$((PASSED + 1))
}

test_fail() {
    echo -e "  ${RED}✗${NC} $1"
    FAILED=$((FAILED + 1))
}

test_skip() {
    echo -e "  ${YELLOW}○${NC} $1 (skipped)"
    SKIPPED=$((SKIPPED + 1))
}

test_warn() {
    echo -e "  ${YELLOW}!${NC} $1"
    WARNED=$((WARNED + 1))
}

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  --full    Run full test including Bookinfo HTTP and mTLS tests"
    echo "  --help    Show this help message"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --full)
                FULL_TEST=true
                shift
                ;;
            --help|-h)
                usage
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                usage
                exit 1
                ;;
        esac
    done
}

# Count pods in a namespace (optionally filtered by label selector) whose Ready condition is True.
count_ready_pods() {
    local ns="$1"
    local selector="${2:-}"
    local args=(-n "${ns}")
    if [[ -n "${selector}" ]]; then
        args+=(-l "${selector}")
    fi

    local count
    count="$(kctl get pods "${args[@]}" \
        -o jsonpath='{range .items[*]}{range .status.conditions[?(@.type=="Ready")]}{.status}{"\n"}{end}{end}' \
        2>/dev/null | grep -c '^True$' || true)"
    echo "${count:-0}"
}

# Test: Prerequisites
test_prerequisites() {
    log_section "Prerequisites"

    if detect_container_runtime; then
        if [[ "${CONTAINER_RUNTIME}" == "podman" ]]; then
            test_pass "Podman running: $(podman version --format '{{.Client.Version}}' 2>/dev/null || echo ok)"
        else
            test_pass "Docker running: $(docker --version | head -1)"
        fi
    elif command -v podman &> /dev/null; then
        test_fail "Podman installed but engine is not running (podman machine start)"
    elif command -v docker &> /dev/null; then
        test_fail "Docker CLI present but daemon is not running"
    else
        test_fail "No container engine (install Podman 6+ or Docker; compose is not required)"
    fi

    if command -v kind &> /dev/null; then
        test_pass "Kind installed: $(kind version)"
    else
        test_fail "Kind not installed"
    fi

    if command -v kubectl &> /dev/null; then
        test_pass "kubectl installed: $(kubectl version --client -o json 2>/dev/null | grep -o '"gitVersion": "[^"]*"' | head -1)"
    else
        test_fail "kubectl not installed"
    fi

    if command -v istioctl &> /dev/null; then
        test_pass "istioctl installed: $(istioctl version --remote=false 2>/dev/null || echo 'version check failed')"
    else
        test_fail "istioctl not installed"
    fi
}

# Test: Kind Cluster
test_cluster() {
    log_section "Kind Cluster (${KUBE_CONTEXT})"

    if kind_cluster_exists "${CLUSTER_NAME}"; then
        test_pass "Cluster '${CLUSTER_NAME}' exists"
    else
        test_fail "Cluster '${CLUSTER_NAME}' does not exist"
        log_info "Run: ./cluster/start.sh"
        return 1
    fi

    if kind_context_exists; then
        test_pass "kubectl context '${KUBE_CONTEXT}' exists"
    else
        test_fail "kubectl context '${KUBE_CONTEXT}' not found"
        return 1
    fi

    if kctl cluster-info &> /dev/null; then
        test_pass "kubectl can connect to cluster (${KUBE_CONTEXT})"
    else
        test_fail "kubectl cannot connect to cluster (${KUBE_CONTEXT})"
        return 1
    fi

    CLUSTER_REACHABLE=true

    local nodes_ready
    nodes_ready="$(kctl get nodes --no-headers 2>/dev/null | grep -c " Ready" || true)"
    if [[ "${nodes_ready:-0}" -ge 1 ]]; then
        test_pass "Nodes ready (${nodes_ready} node(s))"
    else
        test_fail "No nodes ready (${nodes_ready:-0} ready)"
    fi
}

# Test: Istio
test_istio() {
    log_section "Istio Service Mesh"

    if kctl get namespace istio-system &> /dev/null; then
        test_pass "istio-system namespace exists"
    else
        test_fail "istio-system namespace does not exist"
        log_info "Run: istioctl --context ${KUBE_CONTEXT} install -f infrastructure/istio/istio-operator.yaml -y"
        return 1
    fi

    local istiod_ready
    istiod_ready="$(count_ready_pods istio-system "app=istiod")"
    if [[ "${istiod_ready}" -ge 1 ]]; then
        test_pass "Istiod is Ready (${istiod_ready} pod(s))"
    else
        test_fail "Istiod is not Ready"
    fi

    local ingress_ready
    ingress_ready="$(count_ready_pods istio-system "app=istio-ingressgateway")"
    if [[ "${ingress_ready}" -ge 1 ]]; then
        test_pass "Ingress gateway is Ready (${ingress_ready} pod(s))"
    else
        test_fail "Ingress gateway is not Ready"
    fi

    # Check istiod is responding (verify-install removed in 1.28+)
    if ictl proxy-status &> /dev/null; then
        test_pass "Istio control plane responding"
    else
        test_fail "Istio control plane not responding"
    fi

    # Static mesh analysis on istio-system
    local analyze_out line
    if analyze_out="$(ictl analyze -n istio-system 2>&1)"; then
        test_pass "istioctl analyze -n istio-system passed"
    else
        test_fail "istioctl analyze -n istio-system reported issues"
        while IFS= read -r line; do
            echo "    ${line}"
        done <<< "${analyze_out}"
    fi
}

# Test: Argo CD
test_argocd() {
    log_section "Argo CD"

    if kctl get namespace argocd &> /dev/null; then
        test_pass "argocd namespace exists"
    else
        test_fail "argocd namespace does not exist"
        log_info "Run: ./scripts/init-argocd.sh"
        return 1
    fi

    local argocd_pods
    argocd_pods="$(count_ready_pods argocd)"
    if [[ "${argocd_pods}" -ge 4 ]]; then
        test_pass "Argo CD pods Ready (${argocd_pods} pods)"
    else
        test_fail "Not enough Argo CD pods Ready (${argocd_pods} ready, expected >= 4)"
    fi

    if kctl get secret argocd-initial-admin-secret -n argocd &> /dev/null; then
        test_pass "Argo CD admin secret exists"
    else
        test_warn "Argo CD admin secret not found (may have been deleted)"
    fi

    local app_rows
    app_rows="$(kctl get applications -n argocd \
        -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.sync.status}{"\t"}{.status.health.status}{"\n"}{end}' \
        2>/dev/null || true)"

    if [[ -z "${app_rows}" ]]; then
        test_fail "No Argo CD applications found"
        return 0
    fi

    local app_count=0
    local name sync_status health_status
    while IFS=$'\t' read -r name sync_status health_status; do
        [[ -z "${name}" ]] && continue
        app_count=$((app_count + 1))
        sync_status="${sync_status:-Unknown}"
        health_status="${health_status:-Unknown}"
        if [[ "${sync_status}" == "Synced" && "${health_status}" == "Healthy" ]]; then
            test_pass "Application ${name}: ${sync_status} / ${health_status}"
        else
            test_fail "Application ${name}: sync=${sync_status}, health=${health_status}"
        fi
    done <<< "${app_rows}"

    log_info "Checked ${app_count} Argo CD application(s)"
}

# Test: Bookinfo
test_bookinfo() {
    log_section "Bookinfo Application"

    if kctl get namespace bookinfo &> /dev/null; then
        test_pass "bookinfo namespace exists"
    else
        test_skip "bookinfo namespace does not exist"
        return 0
    fi

    local injection
    injection="$(kctl get namespace bookinfo -o jsonpath='{.metadata.labels.istio-injection}' 2>/dev/null || echo "")"
    if [[ "${injection}" == "enabled" ]]; then
        test_pass "Istio injection enabled on namespace"
    else
        test_fail "Istio injection not enabled on namespace"
    fi

    local pods_total pods_ready
    pods_total="$(kctl get pods -n bookinfo --no-headers 2>/dev/null | wc -l | tr -d ' ' || echo "0")"
    pods_ready="$(kctl get pods -n bookinfo --no-headers 2>/dev/null | grep -c "2/2.*Running" || true)"
    pods_ready="${pods_ready:-0}"

    if [[ "${pods_ready}" -eq 6 ]]; then
        test_pass "All Bookinfo pods Ready with sidecars (${pods_ready}/6)"
    elif [[ "${pods_ready}" -gt 0 ]]; then
        test_fail "Only ${pods_ready}/${pods_total} Bookinfo pods Ready with sidecars (expected 6)"
    else
        test_fail "No Bookinfo pods Ready"
    fi

    # Check services
    local services
    services="$(kctl get svc -n bookinfo --no-headers 2>/dev/null | wc -l | tr -d ' ' || echo "0")"
    if [[ "${services}" -ge 4 ]]; then
        test_pass "Bookinfo services created (${services} services)"
    else
        test_fail "Missing Bookinfo services (${services}/4)"
    fi

    # Check Istio resources
    if kctl get gateway bookinfo-gateway -n bookinfo &> /dev/null; then
        test_pass "Bookinfo Gateway exists"
    else
        test_fail "Bookinfo Gateway not found"
    fi

    if kctl get virtualservice bookinfo -n bookinfo &> /dev/null; then
        test_pass "Bookinfo VirtualService exists"
    else
        test_fail "Bookinfo VirtualService not found"
    fi

    local dest_rules
    dest_rules="$(kctl get destinationrules -n bookinfo --no-headers 2>/dev/null | wc -l | tr -d ' ' || echo "0")"
    if [[ "${dest_rules}" -ge 4 ]]; then
        test_pass "DestinationRules created (${dest_rules} rules)"
    else
        test_fail "Missing DestinationRules (${dest_rules}/4)"
    fi

    if kctl get peerauthentication default -n bookinfo &> /dev/null; then
        test_pass "Bookinfo PeerAuthentication exists"
    else
        test_fail "Bookinfo PeerAuthentication not found"
    fi

    local analyze_out line
    if analyze_out="$(ictl analyze -n bookinfo 2>&1)"; then
        test_pass "istioctl analyze -n bookinfo passed"
    else
        test_fail "istioctl analyze -n bookinfo reported issues"
        while IFS= read -r line; do
            echo "    ${line}"
        done <<< "${analyze_out}"
    fi
}

productpage_urls() {
    local ip=""
    ip="$(kctl get svc istio-ingressgateway -n istio-system \
        -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
    if [[ -n "${ip}" ]]; then
        echo "http://${ip}/productpage"
    fi
    echo "http://127.0.0.1:8888/productpage"
    echo "http://127.0.0.1:30000/productpage"
}

# Test: HTTP Access (full test only)
test_http_access() {
    if [[ "${FULL_TEST}" != "true" ]]; then
        return 0
    fi

    log_section "HTTP Access Tests"

    local http_code="000"
    local url=""
    local success_url=""

    while IFS= read -r url; do
        [[ -z "${url}" ]] && continue
        http_code="$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "${url}" 2>/dev/null || echo "000")"
        if [[ "${http_code}" == "200" ]]; then
            success_url="${url}"
            break
        fi
    done < <(productpage_urls)

    if [[ -n "${success_url}" ]]; then
        test_pass "Productpage accessible at ${success_url} (HTTP ${http_code})"
    else
        test_fail "Productpage not accessible (last HTTP ${http_code})"
        log_info "Tried MetalLB IP, localhost:8888, and localhost:30000"
        log_info "On Linux, run ./scripts/configure-metallb.sh if EXTERNAL-IP is <pending>"
    fi

    # App container -> sidecar -> mTLS -> details. Do not curl from istio-proxy;
    # that bypasses outbound interception and fails under STRICT mTLS.
    if kctl exec -n bookinfo deploy/productpage-v1 -c productpage -- \
        python -c 'import urllib.request; urllib.request.urlopen("http://details:9080/details/0", timeout=5).read()' \
        &> /dev/null; then
        test_pass "Internal service connectivity works (mTLS)"
    else
        test_fail "Internal service connectivity failed"
    fi
}

# Test: MetalLB
test_metallb() {
    log_section "MetalLB"

    if ! kctl get namespace metallb-system &> /dev/null; then
        test_skip "metallb-system namespace does not exist"
        return 0
    fi

    test_pass "metallb-system namespace exists"

    local metallb_ready
    metallb_ready="$(count_ready_pods metallb-system)"
    if [[ "${metallb_ready}" -ge 2 ]]; then
        test_pass "MetalLB pods Ready (${metallb_ready} pods)"
    else
        test_fail "MetalLB pods not Ready (${metallb_ready} ready, expected >= 2)"
    fi

    if kctl get ipaddresspool kind-pool -n metallb-system &> /dev/null; then
        test_pass "IPAddressPool kind-pool exists"
    else
        test_fail "IPAddressPool kind-pool not found"
        log_info "Run: ./scripts/configure-metallb.sh"
    fi

    local gw_ip
    gw_ip="$(kctl get svc istio-ingressgateway -n istio-system \
        -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
    if [[ -n "${gw_ip}" ]]; then
        test_pass "Ingress gateway EXTERNAL-IP is ${gw_ip}"
    else
        test_fail "Ingress gateway EXTERNAL-IP is pending"
        log_info "Run: ./scripts/configure-metallb.sh"
    fi
}

# Test: Observability (optional stack)
test_observability() {
    log_section "Observability"

    if ! kctl get namespace observability &> /dev/null; then
        test_skip "Observability stack not deployed"
        return 0
    fi

    test_pass "observability namespace exists"

    local component
    for component in prometheus grafana kiali jaeger; do
        if kctl get deploy "${component}" -n observability -o jsonpath='{.status.availableReplicas}' 2>/dev/null | grep -q '[1-9]'; then
            test_pass "${component} is available"
        else
            test_fail "${component} is not available"
        fi
    done

    if kctl get statefulset loki -n observability -o jsonpath='{.status.readyReplicas}' 2>/dev/null | grep -q '[1-9]'; then
        test_pass "loki is available"
    else
        test_fail "loki is not available"
    fi

    if kctl get ds alloy -n observability &> /dev/null; then
        local alloy_ready
        alloy_ready="$(kctl get ds alloy -n observability -o jsonpath='{.status.numberReady}' 2>/dev/null || echo "0")"
        if [[ "${alloy_ready}" -ge 1 ]]; then
            test_pass "Alloy DaemonSet ready (${alloy_ready} node(s))"
        else
            test_fail "Alloy DaemonSet is not ready"
        fi
    else
        test_fail "Alloy DaemonSet not found"
    fi
}

# Summary
show_summary() {
    log_section "Test Summary"

    local total=$((PASSED + FAILED + SKIPPED + WARNED))

    echo ""
    echo -e "  ${GREEN}Passed:${NC}   ${PASSED}"
    echo -e "  ${RED}Failed:${NC}   ${FAILED}"
    echo -e "  ${YELLOW}Warnings:${NC} ${WARNED}"
    echo -e "  ${YELLOW}Skipped:${NC}  ${SKIPPED}"
    echo -e "  Total:    ${total}"
    echo ""

    if [[ "${FAILED}" -eq 0 ]]; then
        echo -e "${GREEN}All tests passed!${NC}"
        echo ""
        echo "Your environment is ready. Access:"
        echo "  - Bookinfo: MetalLB EXTERNAL-IP/productpage (Linux) or http://localhost:30000/productpage"
        echo "  - Argo CD:  https://localhost:8081 (run ./scripts/port-forward.sh)"
    else
        echo -e "${RED}Some tests failed.${NC}"
        echo ""
        echo "Review the failures above and run the suggested commands."
    fi
    echo ""
}

main() {
    parse_args "$@"

    echo "========================================"
    echo "  Kind + Istio + Argo CD Test Suite"
    echo "========================================"

    detect_container_runtime || true

    test_prerequisites
    test_cluster || true

    if [[ "${CLUSTER_REACHABLE}" == "true" ]]; then
        test_istio || true
        test_argocd || true
        test_metallb || true
        test_bookinfo || true
        test_observability || true
        test_http_access || true
    else
        log_section "Cluster Workloads"
        test_skip "Skipping Istio, Argo CD, MetalLB, Bookinfo, Observability, and HTTP checks (cluster unreachable)"
    fi

    show_summary

    # Exit with failure if any tests failed
    [[ "${FAILED}" -eq 0 ]]
}

main "$@"
