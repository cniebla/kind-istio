#!/usr/bin/env bash
# Description: Verify CLI versions against the README version matrix
# Usage: ./check-versions.sh

set -euo pipefail

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/container-runtime.sh
source "${SCRIPT_DIR}/lib/container-runtime.sh"
# shellcheck source=lib/lab-profile.sh
source "${SCRIPT_DIR}/lib/lab-profile.sh"

readonly MIN_KIND="0.32.0"
readonly MIN_KUBECTL="1.36.0"
readonly MIN_ISTIOCTL="1.30.3"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Return 0 if $1 >= $2 (dotted numeric versions, leading v stripped).
version_ge() {
    local a="${1#v}" b="${2#v}"
    [ "$(printf '%s\n' "${a}" "${b}" | sort -V | head -1)" = "${b}" ]
}

extract_semver() {
    grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1
}

FAIL=0

check_kind() {
    if ! command -v kind >/dev/null 2>&1; then
        log_error "kind is not installed (need >= ${MIN_KIND})"
        FAIL=1
        return
    fi
    local ver
    ver="$(kind version | extract_semver || true)"
    if [[ -z "${ver}" ]]; then
        log_error "could not parse kind version from: $(kind version)"
        FAIL=1
        return
    fi
    if version_ge "${ver}" "${MIN_KIND}"; then
        log_info "kind ${ver} (>= ${MIN_KIND})"
    else
        log_error "kind ${ver} is too old (need >= ${MIN_KIND})"
        FAIL=1
    fi
}

check_kubectl() {
    if ! command -v kubectl >/dev/null 2>&1; then
        log_error "kubectl is not installed (need >= ${MIN_KUBECTL})"
        FAIL=1
        return
    fi
    local ver
    ver="$(kubectl version --client -o json 2>/dev/null | grep -oE '"gitVersion": *"v?[0-9]+\.[0-9]+\.[0-9]+"' | head -1 | extract_semver || true)"
    if [[ -z "${ver}" ]]; then
        ver="$(kubectl version --client 2>/dev/null | extract_semver || true)"
    fi
    if [[ -z "${ver}" ]]; then
        log_error "could not parse kubectl version (is this the gcloud stub?)"
        FAIL=1
        return
    fi
    if version_ge "${ver}" "${MIN_KUBECTL}"; then
        log_info "kubectl ${ver} (>= ${MIN_KUBECTL})"
    else
        log_error "kubectl ${ver} is too old (need >= ${MIN_KUBECTL})"
        FAIL=1
    fi
}

check_istioctl() {
    if ! command -v istioctl >/dev/null 2>&1; then
        log_error "istioctl is not installed (need ${MIN_ISTIOCTL})"
        FAIL=1
        return
    fi
    local ver
    ver="$(istioctl version --remote=false 2>/dev/null | extract_semver || true)"
    if [[ -z "${ver}" ]]; then
        log_error "could not parse istioctl version"
        FAIL=1
        return
    fi
    if version_ge "${ver}" "${MIN_ISTIOCTL}"; then
        log_info "istioctl ${ver} (>= ${MIN_ISTIOCTL})"
    else
        log_error "istioctl ${ver} is too old (need >= ${MIN_ISTIOCTL})"
        FAIL=1
    fi
}

check_runtime() {
    if detect_container_runtime; then
        log_info "container engine: ${CONTAINER_RUNTIME}"
    else
        log_error "no running container engine (Podman 6+ or Docker)"
        FAIL=1
    fi
}

main() {
    echo "========================================"
    echo "  Version check (README matrix)"
    echo "========================================"
    check_runtime
    check_kind
    check_kubectl
    check_istioctl
    print_lab_profile_hint
    if [[ "${FAIL}" -ne 0 ]]; then
        echo ""
        log_error "Install or upgrade CLIs to match the root README version matrix."
        exit 1
    fi
    echo ""
    log_info "CLI versions look good."
}

main "$@"
