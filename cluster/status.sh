#!/usr/bin/env bash
# Description: Show Kind cluster status and information
# Usage: ./status.sh [--help]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
readonly SCRIPT_DIR PROJECT_DIR
# shellcheck source=../scripts/lib/common.sh
source "${PROJECT_DIR}/scripts/lib/common.sh"
# shellcheck source=../scripts/lib/container-runtime.sh
source "${PROJECT_DIR}/scripts/lib/container-runtime.sh"

usage() {
    echo "Usage: $0 [--help]"
    echo ""
    echo "Displays cluster, node, and workload status for '${CLUSTER_NAME}' (${KUBE_CONTEXT})."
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

section() {
    echo ""
    echo -e "${BLUE}=== $1 ===${NC}"
}

cluster_exists() {
    detect_container_runtime || true
    kind_cluster_exists "${CLUSTER_NAME}"
}

show_status() {
    if ! cluster_exists; then
        log_error "Cluster '${CLUSTER_NAME}' does not exist."
        echo ""
        echo "To create the cluster, run: ./cluster/start.sh"
        exit 1
    fi

    require_kind_context

    section "Cluster Info (${KUBE_CONTEXT})"
    kctl cluster-info 2>/dev/null || log_warn "Cannot connect to cluster"

    section "Nodes"
    kctl get nodes -o wide 2>/dev/null || log_warn "Cannot get nodes"

    section "Node Resources"
    kctl top nodes 2>/dev/null || echo "(metrics-server not installed)"

    section "System Pods (kube-system)"
    kctl get pods -n kube-system 2>/dev/null || log_warn "Cannot get system pods"

    # Check for Istio
    if kctl get namespace istio-system &> /dev/null; then
        section "Istio Pods"
        kctl get pods -n istio-system 2>/dev/null
    else
        section "Istio"
        echo "Not installed"
    fi

    # Check for Argo CD
    if kctl get namespace argocd &> /dev/null; then
        section "Argo CD Pods"
        kctl get pods -n argocd 2>/dev/null

        section "Argo CD Applications"
        kctl get applications -n argocd 2>/dev/null || echo "No applications found"
    else
        section "Argo CD"
        echo "Not installed"
    fi

    # Check for Bookinfo
    if kctl get namespace bookinfo &> /dev/null; then
        section "Bookinfo Pods"
        kctl get pods -n bookinfo 2>/dev/null
    fi

    # Check for Observability
    if kctl get namespace observability &> /dev/null; then
        section "Observability Pods"
        kctl get pods -n observability 2>/dev/null
    fi

    section "Port Mappings"
    echo "Host Port 30000 / 8888 -> NodePort 30000 (Istio Ingress Gateway HTTP)"
    echo "Host Port 30001 / 8443 -> NodePort 30001 (Istio Ingress Gateway HTTPS)"

    section "Quick Access"
    echo "Bookinfo:  http://localhost:30000/productpage (Kind NodePort mapping)"
    echo "Argo CD:   https://localhost:8081 (requires ./scripts/port-forward.sh)"
    echo ""
}

main() {
    parse_args "$@"

    echo "========================================"
    echo "  Kind Cluster Status - ${CLUSTER_NAME}"
    echo "========================================"

    show_status
}

main "$@"
