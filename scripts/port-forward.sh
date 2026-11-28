#!/usr/bin/env bash
# Description: Start port forwarding for the Argo CD UI
# Usage: ./port-forward.sh [--port <local-port>]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

LOCAL_PORT=8081

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Port-forwards the Argo CD UI (svc/argocd-server) on context '${KUBE_CONTEXT}'."
    echo ""
    echo "Options:"
    echo "  --port <port>   Local port to bind (default: ${LOCAL_PORT})"
    echo "  --help, -h      Show this help message"
    echo ""
    echo "Services:"
    echo "  Argo CD:   https://localhost:${LOCAL_PORT}"
    echo "  Bookinfo:  http://localhost:30000/productpage (Kind NodePort; no port-forward needed)"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --port)
                if [[ $# -lt 2 || ! "$2" =~ ^[0-9]+$ ]]; then
                    log_error "--port requires a numeric port"
                    exit 1
                fi
                LOCAL_PORT="$2"
                shift 2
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

check_port_available() {
    local port="$1"
    if command -v lsof >/dev/null 2>&1; then
        if lsof -iTCP:"${port}" -sTCP:LISTEN -P -n >/dev/null 2>&1; then
            log_error "Local port ${port} is already in use"
            return 1
        fi
    elif command -v ss >/dev/null 2>&1; then
        if ss -tln 2>/dev/null | grep -qE "[:.]${port}[[:space:]]"; then
            log_error "Local port ${port} is already in use"
            return 1
        fi
    fi
    return 0
}

forward_argocd() {
    require_kind_context

    if ! kctl get namespace argocd &> /dev/null; then
        log_error "Argo CD namespace not found in context '${KUBE_CONTEXT}'"
        log_error "Run ./scripts/init-argocd.sh first"
        return 1
    fi

    check_port_available "${LOCAL_PORT}"

    log_info "Starting Argo CD port-forward (${KUBE_CONTEXT})..."
    log_info "Argo CD UI: https://localhost:${LOCAL_PORT}"
    echo "  Bookinfo:   http://localhost:30000/productpage (Kind NodePort)"
    echo ""
    log_warn "Press Ctrl+C to stop"
    echo ""

    kctl port-forward svc/argocd-server -n argocd "${LOCAL_PORT}:443"
}

main() {
    parse_args "$@"

    echo "========================================"
    echo "  Argo CD Port Forwarding"
    echo "========================================"
    echo ""

    forward_argocd
}

main "$@"
