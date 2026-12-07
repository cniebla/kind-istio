#!/usr/bin/env bash
# Description: Configure MetalLB IP address pool based on the Kind container network subnet
# Usage: ./configure-metallb.sh [--help]

set -euo pipefail

readonly POOL_NAME="kind-pool"
readonly NAMESPACE="metallb-system"
readonly KIND_NETWORK="kind"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/container-runtime.sh
source "${SCRIPT_DIR}/lib/container-runtime.sh"

usage() {
    echo "Usage: $0 [--help]"
    echo ""
    echo "Inspects the '${KIND_NETWORK}' container network subnet (Podman or Docker)"
    echo "and updates the MetalLB IPAddressPool (${POOL_NAME}) in '${NAMESPACE}'."
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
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

check_prerequisites() {
    log_info "Checking prerequisites..."

    if ! detect_container_runtime; then
        log_error "No running container engine found (podman or docker)"
        exit 1
    fi
    log_info "Using container engine: ${CONTAINER_RUNTIME}"

    require_kind_context

    if ! kctl cluster-info &> /dev/null; then
        log_error "Cannot connect to Kubernetes cluster (${KUBE_CONTEXT})"
        log_error "Make sure the cluster is running: ./cluster/start.sh"
        exit 1
    fi
}

get_kind_subnet() {
    local subnet
    # Filter to the first IPv4 CIDR (ignores IPv6 subnets)
    subnet="$(container_network_inspect "${KIND_NETWORK}" 2>/dev/null \
        | grep -E '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$' | head -1 || true)"

    if [[ -z "${subnet}" ]]; then
        log_error "Could not inspect ${CONTAINER_RUNTIME} network '${KIND_NETWORK}' for an IPv4 subnet"
        log_error "Make sure the Kind cluster exists: kind get nodes --name ${CLUSTER_NAME}"
        exit 1
    fi

    echo "${subnet}"
}

_int_to_ipv4() {
    local n="$1"
    printf '%d.%d.%d.%d' \
        $(( (n >> 24) & 255 )) \
        $(( (n >> 16) & 255 )) \
        $(( (n >> 8) & 255 )) \
        $(( n & 255 ))
}

compute_ip_range() {
    local subnet="$1"

    if [[ ! "${subnet}" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})/([0-9]{1,2})$ ]]; then
        log_error "Invalid IPv4 CIDR subnet: '${subnet}'"
        return 1
    fi

    local o1="${BASH_REMATCH[1]}"
    local o2="${BASH_REMATCH[2]}"
    local o3="${BASH_REMATCH[3]}"
    local o4="${BASH_REMATCH[4]}"
    local prefix="${BASH_REMATCH[5]}"

    if (( o1 > 255 || o2 > 255 || o3 > 255 || o4 > 255 || prefix < 8 || prefix > 32 )); then
        log_error "Out-of-range IPv4 CIDR subnet: '${subnet}'"
        return 1
    fi

    if (( prefix > 26 )); then
        log_error "Subnet '${subnet}' (/${prefix}) is too small for a MetalLB pool (need /26 or larger)"
        return 1
    fi

    local ip_int=$(( (o1 << 24) | (o2 << 16) | (o3 << 8) | o4 ))
    local host_bits=$(( 32 - prefix ))
    local mask=$(( (0xFFFFFFFF << host_bits) & 0xFFFFFFFF ))
    local network=$(( ip_int & mask ))
    local broadcast=$(( network | (~mask & 0xFFFFFFFF) ))

    local start_int end_int
    if (( prefix <= 24 )); then
        # Allocate .200-.250 inside the last /24 of the subnet (well above Kind node IPs)
        local last_slash24=$(( broadcast & 0xFFFFFF00 ))
        start_int=$(( last_slash24 + 200 ))
        end_int=$(( last_slash24 + 250 ))
    else
        # For /25 and /26 subnets, allocate a 16-IP slice near the top before broadcast
        start_int=$(( broadcast - 20 ))
        end_int=$(( broadcast - 5 ))
    fi

    echo "$(_int_to_ipv4 "${start_int}")-$(_int_to_ipv4 "${end_int}")"
}

wait_for_metallb() {
    log_info "Waiting for MetalLB controller to be ready..."

    # Resolve the controller deployment name: Helm uses 'metallb-controller', native uses 'controller'
    local controller_name
    controller_name="$(kctl get deployment -n "${NAMESPACE}" --no-headers 2>/dev/null \
        | awk '{print $1}' | grep -E '^(metallb-)?controller$' | head -1 || true)"

    if [[ -z "${controller_name}" ]]; then
        log_error "MetalLB controller deployment not found in namespace '${NAMESPACE}'"
        log_error "Make sure MetalLB is installed (check Argo CD or run: kubectl --context ${KUBE_CONTEXT} get pods -n ${NAMESPACE})"
        exit 1
    fi

    kctl wait --for=condition=Available "deployment/${controller_name}" \
        -n "${NAMESPACE}" --timeout=120s
}

apply_pool_config() {
    local ip_range="$1"

    log_info "Applying IP address pool: ${ip_range}"

    # Server-side apply avoids a client-side GET-then-POST AlreadyExists race
    # when Argo CD's metallb-config app creates kind-pool concurrently.
    kctl apply --server-side --force-conflicts -f - <<EOF
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata:
  name: ${POOL_NAME}
  namespace: ${NAMESPACE}
  labels:
    app.kubernetes.io/name: metallb-pool
    app.kubernetes.io/part-of: kind-istio
    app.kubernetes.io/managed-by: argocd
spec:
  addresses:
    - ${ip_range}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata:
  name: kind-l2
  namespace: ${NAMESPACE}
  labels:
    app.kubernetes.io/name: metallb-l2-advertisement
    app.kubernetes.io/part-of: kind-istio
    app.kubernetes.io/managed-by: argocd
spec:
  ipAddressPools:
    - ${POOL_NAME}
EOF
}

main() {
    parse_args "$@"

    echo "========================================"
    echo "  MetalLB IP Pool Configuration"
    echo "========================================"
    echo ""

    check_prerequisites

    log_info "Detecting Kind '${KIND_NETWORK}' network subnet..."
    local subnet
    subnet="$(get_kind_subnet)"
    log_info "Detected subnet: ${subnet}"

    local ip_range
    ip_range="$(compute_ip_range "${subnet}")"
    log_info "Computed IP range: ${ip_range}"

    wait_for_metallb
    apply_pool_config "${ip_range}"

    echo ""
    log_info "MetalLB configured successfully!"
    echo ""
    echo "IP range assigned: ${ip_range}"
    echo ""
    echo "Verify LoadBalancer services:"
    echo "  kubectl --context ${KUBE_CONTEXT} get svc --all-namespaces | grep LoadBalancer"
    echo ""
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
