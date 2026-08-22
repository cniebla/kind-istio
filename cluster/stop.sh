#!/usr/bin/env bash
# Description: Stop and delete the Kind cluster
# Usage: ./stop.sh [--yes]

set -euo pipefail

readonly CLUSTER_NAME="istio-learning"
YES=false

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

cluster_exists() {
    # shellcheck source=../scripts/lib/container-runtime.sh
    source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/container-runtime.sh"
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
    # Remove the kubectl context if it still exists
    if kubectl config get-contexts "kind-${CLUSTER_NAME}" &> /dev/null; then
        log_info "Removing kubectl context..."
        kubectl config delete-context "kind-${CLUSTER_NAME}" 2>/dev/null || true
    fi
}

cleanup_kind_network() {
    # Kind sometimes leaves an empty 'kind' network after the last cluster is deleted.
    local runtime=""
    if command -v podman >/dev/null 2>&1 && podman info >/dev/null 2>&1; then
        runtime=podman
    elif command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
        runtime=docker
    else
        return 0
    fi

    if "${runtime}" network inspect kind >/dev/null 2>&1; then
        if [[ -z "$("${runtime}" network inspect kind --format '{{range .Containers}}{{.Name}}{{end}}' 2>/dev/null)" ]]; then
            log_info "Removing unused '${runtime}' network 'kind'..."
            "${runtime}" network rm kind >/dev/null || true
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
            --help)
                echo "Usage: $0 [--yes]"
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                exit 1
                ;;
        esac
    done
}

main() {
    echo "========================================"
    echo "  Kind Cluster Cleanup"
    echo "========================================"
    echo ""

    parse_args "$@"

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
