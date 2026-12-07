#!/usr/bin/env bash
# Description: Create and start the Kind cluster for Istio learning (reuses existing cluster by default)
# Usage: ./start.sh [--recreate] [--yes]

set -euo pipefail

YES=false
RECREATE=false
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
readonly SCRIPT_DIR PROJECT_DIR
readonly CONFIG_FILE="${SCRIPT_DIR}/kind-config.yaml"
# shellcheck source=../scripts/lib/common.sh
source "${PROJECT_DIR}/scripts/lib/common.sh"
# shellcheck source=../scripts/lib/container-runtime.sh
source "${PROJECT_DIR}/scripts/lib/container-runtime.sh"

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Creates the Kind cluster '${CLUSTER_NAME}', or reuses it if it already exists."
    echo ""
    echo "Options:"
    echo "  --recreate     Delete and recreate the cluster if it already exists"
    echo "  --yes, -y      Confirm cluster deletion non-interactively (with --recreate)"
    echo "  --help, -h     Show this help message"
}

check_prerequisites() {
    log_info "Checking prerequisites..."

    if ! command -v kind &> /dev/null; then
        log_error "kind is not installed. Please install it first."
        echo "  macOS (Homebrew):  brew install kind"
        echo "  Linux (amd64):     curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.33.0/kind-linux-amd64 && chmod +x ./kind && sudo mv ./kind /usr/local/bin/kind"
        exit 1
    fi

    if ! command -v kubectl &> /dev/null; then
        log_error "kubectl is not installed. Please install it first."
        exit 1
    fi

    if ! detect_container_runtime; then
        log_error "No running container engine found."
        echo "  Prefer Podman:  podman machine start"
        echo "  Or Docker:      start Docker Desktop"
        echo "  docker-compose is not required for this lab."
        exit 1
    fi

    log_info "Using container engine: ${CONTAINER_RUNTIME} (KIND_EXPERIMENTAL_PROVIDER=${KIND_EXPERIMENTAL_PROVIDER})"
    log_info "All prerequisites met."
}

cluster_exists() {
    kind_cluster_exists "${CLUSTER_NAME}"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --recreate)
                RECREATE=true
                shift
                ;;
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

create_cluster() {
    if cluster_exists; then
        if [[ "${RECREATE}" != "true" ]]; then
            log_info "Cluster '${CLUSTER_NAME}' already exists; reusing it (pass --recreate to rebuild)."
            return 0
        fi

        log_warn "Cluster '${CLUSTER_NAME}' already exists and --recreate was requested."
        local reply="N"
        if [[ "${YES}" == "true" ]]; then
            reply="y"
        elif [[ -t 0 ]]; then
            read -p "Do you want to delete and recreate it? (y/N): " -n 1 -r
            echo
            reply="${REPLY}"
        else
            log_error "Refusing to recreate cluster without --yes in non-interactive mode"
            exit 1
        fi

        if [[ "${reply}" =~ ^[Yy]$ ]]; then
            log_info "Deleting existing cluster..."
            kind delete cluster --name "${CLUSTER_NAME}"
        else
            log_info "Cancelled recreation; using existing cluster."
            return 0
        fi
    fi

    log_info "Creating Kind cluster '${CLUSTER_NAME}'..."
    log_info "Using config: ${CONFIG_FILE}"

    kind create cluster --config "${CONFIG_FILE}"

    log_info "Cluster created successfully!"
}

wait_for_nodes() {
    require_kind_context
    log_info "Waiting for nodes to be ready (${KUBE_CONTEXT})..."

    kctl wait --for=condition=Ready nodes --all --timeout=120s

    log_info "All nodes are ready!"
}

show_cluster_info() {
    echo ""
    log_info "Cluster Information (${KUBE_CONTEXT}):"
    echo "----------------------------------------"
    kctl cluster-info
    echo ""
    echo "Nodes:"
    kctl get nodes -o wide
    echo ""
    echo "----------------------------------------"
    log_info "Cluster '${CLUSTER_NAME}' is ready!"
    echo ""
    echo "Next steps:"
    echo "  ./scripts/bootstrap.sh                  # lean profile"
    echo "  ./scripts/bootstrap.sh --with-observability"
    echo ""
}

main() {
    parse_args "$@"

    echo "========================================"
    echo "  Kind Cluster Setup - Istio Learning"
    echo "========================================"
    echo ""

    check_prerequisites
    create_cluster
    wait_for_nodes
    show_cluster_info
}

main "$@"
