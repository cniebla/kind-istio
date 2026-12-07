#!/usr/bin/env bash
# Description: Verify CLI versions against the README version matrix
# Usage: ./check-versions.sh [--strict] [--allow-drift]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/container-runtime.sh
source "${SCRIPT_DIR}/lib/container-runtime.sh"
# shellcheck source=lib/lab-profile.sh
source "${SCRIPT_DIR}/lib/lab-profile.sh"

readonly MIN_KIND="0.33.0"
readonly TARGET_K8S_MINOR="1.37"
readonly MIN_KUBECTL="1.36.0"      # Kubernetes v1.37 supports ±1 minor skew (1.36..1.38)
readonly MAX_KUBECTL_MINOR="1.38"
readonly RECOMMENDED_KUBECTL="1.37.0"
readonly MIN_ISTIOCTL="1.32.1"
readonly TARGET_ISTIO_MINOR="1.32"

STRICT=false
FAIL=0
DRIFT=0

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Checks local CLI versions against the root README version matrix."
    echo ""
    echo "Options:"
    echo "  --strict        Fail if istioctl minor != ${TARGET_ISTIO_MINOR}.x or kubectl exceeds ±1 skew for K8s ${TARGET_K8S_MINOR}"
    echo "  --allow-drift   Warn instead of failing on minor-version drift (default)"
    echo "  --help, -h      Show this help message"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --strict)
                STRICT=true
                shift
                ;;
            --allow-drift)
                STRICT=false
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

# Return 0 if $1 >= $2 (dotted numeric versions, leading v stripped).
version_ge() {
    local a="${1#v}" b="${2#v}"
    [ "$(printf '%s\n' "${a}" "${b}" | sort -V | head -1)" = "${b}" ]
}

extract_semver() {
    grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1
}

major_minor() {
    local v="${1#v}"
    echo "${v%.*}"
}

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
        log_error "kubectl is not installed (need ${MIN_KUBECTL}..${MAX_KUBECTL_MINOR}.x for K8s ${TARGET_K8S_MINOR})"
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

    local mm skew_range
    mm="$(major_minor "${ver}")"
    skew_range="${MIN_KUBECTL%.*}–${MAX_KUBECTL_MINOR}"
    if ! version_ge "${ver}" "${MIN_KUBECTL}"; then
        log_error "kubectl ${ver} is too old for Kubernetes ${TARGET_K8S_MINOR} (supported skew: ${skew_range})"
        FAIL=1
    elif ! version_ge "${MAX_KUBECTL_MINOR}.999" "${ver}"; then
        log_warn "kubectl ${ver} exceeds Kubernetes ${TARGET_K8S_MINOR} ±1 minor skew (supported: ${skew_range})"
        DRIFT=1
    elif ! version_ge "${ver}" "${RECOMMENDED_KUBECTL}"; then
        log_warn "kubectl ${ver} is within K8s ${TARGET_K8S_MINOR} skew (${skew_range}), but README recommends >= ${RECOMMENDED_KUBECTL}"
    else
        log_info "kubectl ${ver} (within K8s ${TARGET_K8S_MINOR} ±1 skew: ${mm})"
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

    local mm
    mm="$(major_minor "${ver}")"
    if ! version_ge "${ver}" "${MIN_ISTIOCTL}"; then
        log_error "istioctl ${ver} is too old (need >= ${MIN_ISTIOCTL})"
        FAIL=1
    elif [[ "${mm}" != "${TARGET_ISTIO_MINOR}" ]]; then
        log_warn "istioctl ${ver} minor (${mm}) differs from README matrix (${TARGET_ISTIO_MINOR}.x; istio-operator.yaml pins tag ${MIN_ISTIOCTL})"
        DRIFT=1
    else
        log_info "istioctl ${ver} (matches ${TARGET_ISTIO_MINOR}.x)"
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
    parse_args "$@"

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
    if [[ "${DRIFT}" -ne 0 && "${STRICT}" == "true" ]]; then
        echo ""
        log_error "Version drift detected (--strict enabled). Align CLIs with the root README version matrix or omit --strict."
        exit 1
    fi
    echo ""
    if [[ "${DRIFT}" -ne 0 ]]; then
        log_warn "CLI versions meet minimums, with minor-version drift noted above."
    else
        log_info "CLI versions look good."
    fi
}

main "$@"
