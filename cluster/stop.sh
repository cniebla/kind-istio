#!/usr/bin/env bash
# Description: Stop and delete the Kind cluster
# Usage: ./stop.sh [--yes]

set -euo pipefail

YES=false
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
readonly SCRIPT_DIR PROJECT_DIR
# shellcheck source=../scripts/lib/common.sh
source "${PROJECT_DIR}/scripts/lib/common.sh"
# shellcheck source=../scripts/lib/container-runtime.sh
source "${PROJECT_DIR}/scripts/lib/container-runtime.sh"

usage() {
    echo "Usage: $0 [--yes]"
    echo ""
    echo "Deletes the Kind cluster '${CLUSTER_NAME}', removes its kubectl context,"
    echo "and removes the 'kind' container network if no containers remain attached."
}

cluster_exists() {
    detect_container_runtime || true
    kind_cluster_exists "${CLUSTER_NAME}"
}

delete_cluster() {
    if ! cluster_exists; then
        log_warn "Cluster '${CLUSTER_NAME}' does not exist."
        return 0
    fi

    log_info "Deleting Kind cluster '${CLUSTER_NAME}'..."

    kind delete cluster --name "${CLUSTER_NAME}"

    log_info "Cluster deleted successfully!"
}

cleanup_context() {
    if kind_context_exists; then
        log_info "Removing kubectl context '${KUBE_CONTEXT}'..."
        kubectl config delete-context "${KUBE_CONTEXT}" 2>/dev/null || true
    fi
}

cleanup_kind_network() {
    # Kind sometimes leaves an empty 'kind' network after the last cluster is deleted.
    if [[ -z "${CONTAINER_RUNTIME}" ]] && ! detect_container_runtime; then
        return 0
    fi

    if "${CONTAINER_RUNTIME}" network inspect kind >/dev/null 2>&1; then
        if ! container_network_in_use kind; then
            log_info "Removing unused '${CONTAINER_RUNTIME}' network 'kind'..."
            "${CONTAINER_RUNTIME}" network rm kind >/dev/null || true
        fi
    fi
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --yes|-y)
                YES=true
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

main() {
    parse_args "$@"

    echo "========================================"
    echo "  Kind Cluster Cleanup"
    echo "========================================"
    echo ""

    if cluster_exists && [[ "${YES}" != "true" ]]; then
        if [[ ! -t 0 ]]; then
            log_error "Refusing to delete without --yes in non-interactive mode"
            exit 1
        fi
        read -p "Are you sure you want to delete cluster '${CLUSTER_NAME}'? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            log_info "Cancelled."
            exit 0
        fi
    fi

    delete_cluster
    cleanup_context
    cleanup_kind_network

    echo ""
    log_info "Cleanup complete!"
    echo ""
    echo "To recreate the cluster, run: ./cluster/start.sh"
}

main "$@"
