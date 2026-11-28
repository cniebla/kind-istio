#!/usr/bin/env bash
# Description: Retrieve the Argo CD initial admin password
# Usage: ./get-argocd-password.sh [--raw]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

RAW=false

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  --raw       Print only the decoded password (for scripts / subshells)"
    echo "  --help, -h  Show this help message"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --raw)
                RAW=true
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
    require_kind_context

    # Check if Argo CD namespace exists
    if ! kctl get namespace argocd &> /dev/null; then
        log_error "Argo CD namespace not found in context '${KUBE_CONTEXT}'"
        echo "Run ./scripts/init-argocd.sh first" >&2
        exit 1
    fi

    # Check if secret exists
    if ! kctl get secret argocd-initial-admin-secret -n argocd &> /dev/null; then
        log_error "Argo CD admin secret not found"
        echo "Argo CD may still be initializing, or the password was already changed" >&2
        exit 1
    fi

    # Get and decode the password
    local password
    password="$(kctl -n argocd get secret argocd-initial-admin-secret \
        -o jsonpath="{.data.password}" | base64 -d)"

    if [[ "${RAW}" == "true" ]]; then
        printf '%s\n' "${password}"
        return 0
    fi

    echo ""
    log_info "Argo CD Admin Credentials (${KUBE_CONTEXT})"
    echo "========================="
    echo "Username: admin"
    echo "Password: ${password}"
    echo ""
    echo "Access UI: https://localhost:8081"
    echo "(Run ./scripts/port-forward.sh first)"
    echo ""
}

main "$@"
