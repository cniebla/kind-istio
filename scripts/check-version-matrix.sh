#!/usr/bin/env bash
# Description: Verify version consistency across README.md, manifests, scripts, and .tool-versions
# Usage: ./check-version-matrix.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"
readonly SCRIPT_DIR PROJECT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

FAIL=0

extract_readme_version() {
    local component="$1"
    awk -F'|' -v comp="${component}" '
        $2 ~ "^[[:space:]]*" comp "[[:space:]]*$" {
            val = $3
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
            print val
            exit
        }
    ' "${PROJECT_DIR}/README.md"
}

assert_contains() {
    local file="$1"
    local pattern="$2"
    local desc="$3"
    if grep -qE "${pattern}" "${PROJECT_DIR}/${file}"; then
        log_info "OK: ${desc} (${file})"
    else
        log_error "DRIFT: ${desc} — expected pattern '${pattern}' in ${file}"
        FAIL=1
    fi
}

main() {
    local k8s_ver kind_ver istio_ver argocd_ver metallb_ver
    k8s_ver="$(extract_readme_version "Kubernetes")"
    kind_ver="$(extract_readme_version "Kind")"
    istio_ver="$(extract_readme_version "Istio")"
    argocd_ver="$(extract_readme_version "Argo CD")"
    metallb_ver="$(extract_readme_version "MetalLB")"

    local k8s_num="${k8s_ver#v}"
    local k8s_minor="${k8s_num%.*}"
    local kind_num="${kind_ver#v}"
    local istio_minor="${istio_ver%.*}"

    echo "========================================"
    echo "  Version Matrix Consistency Check"
    echo "========================================"
    echo "  README.md: K8s=${k8s_ver} Kind=${kind_ver} Istio=${istio_ver} ArgoCD=${argocd_ver} MetalLB=${metallb_ver}"
    echo ""

    assert_contains "cluster/kind-config.yaml" "kindest/node:${k8s_ver}@" "Kind node image matches Kubernetes ${k8s_ver}"
    assert_contains "infrastructure/istio/istio-operator.yaml" "^[[:space:]]*tag:[[:space:]]*${istio_ver}$" "IstioOperator spec.tag matches Istio ${istio_ver}"
    assert_contains "scripts/init-argocd.sh" "ARGOCD_VERSION=\"${argocd_ver}\"" "init-argocd.sh matches Argo CD ${argocd_ver}"
    assert_contains "infrastructure/argocd/install.yaml" "version:[[:space:]]*\"${argocd_ver}\"" "install.yaml matches Argo CD ${argocd_ver}"
    assert_contains "infrastructure/argocd/apps/metallb-app.yaml" "targetRevision:[[:space:]]*${metallb_ver}$" "metallb-app.yaml matches MetalLB ${metallb_ver}"
    assert_contains "scripts/check-versions.sh" "MIN_KIND=\"${kind_num}\"" "check-versions.sh MIN_KIND matches Kind ${kind_num}"
    assert_contains "scripts/check-versions.sh" "TARGET_K8S_MINOR=\"${k8s_minor}\"" "check-versions.sh TARGET_K8S_MINOR matches ${k8s_minor}"
    assert_contains "scripts/check-versions.sh" "MIN_ISTIOCTL=\"${istio_ver}\"" "check-versions.sh MIN_ISTIOCTL matches Istio ${istio_ver}"
    assert_contains "scripts/check-versions.sh" "TARGET_ISTIO_MINOR=\"${istio_minor}\"" "check-versions.sh TARGET_ISTIO_MINOR matches ${istio_minor}"
    assert_contains ".tool-versions" "^kind ${kind_num}$" ".tool-versions kind matches ${kind_num}"
    assert_contains ".tool-versions" "^kubectl ${k8s_minor}\." ".tool-versions kubectl matches K8s ${k8s_minor}.x"
    assert_contains ".tool-versions" "^istioctl ${istio_ver}$" ".tool-versions istioctl matches ${istio_ver}"

    echo ""
    if [[ "${FAIL}" -ne 0 ]]; then
        log_error "Version matrix drift detected!"
        exit 1
    fi
    log_info "All files match the README.md version matrix."
}

main "$@"
