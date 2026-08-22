#!/usr/bin/env bash
# Description: Idempotent Kind + Istio + Argo CD lab bring-up
# Usage: ./bootstrap.sh [--with-observability] [--recreate] [--skip-credentials]

set -euo pipefail

readonly CLUSTER_NAME="istio-learning"
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"
# shellcheck source=lib/container-runtime.sh
source "${SCRIPT_DIR}/lib/container-runtime.sh"
# shellcheck source=lib/lab-profile.sh
source "${SCRIPT_DIR}/lib/lab-profile.sh"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

WITH_OBSERVABILITY=false
RECREATE=false
SKIP_CREDENTIALS=true

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }
log_step() { echo -e "${BLUE}[STEP]${NC} $1"; }

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Bring up the lab after the Kind node exists (or create it)."
    echo "Default profile is lean (no Prometheus/Grafana/Kiali/Jaeger/Loki/Alloy)."
    echo ""
    echo "Options:"
    echo "  --with-observability   Deploy the optional observability Application"
    echo "  --recreate             Delete the Kind cluster first"
    echo "  --skip-credentials     Skip Argo CD repo credentials (default)"
    echo "  --help                 Show this help message"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --with-observability)
                WITH_OBSERVABILITY=true
                shift
                ;;
            --recreate)
                RECREATE=true
                shift
                ;;
            --skip-credentials)
                SKIP_CREDENTIALS=true
                shift
                ;;
            --help)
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

wait_ns_ready() {
    local ns="$1"
    local timeout="${2:-180}"
    kubectl wait --for=condition=Ready pods --all -n "${ns}" --timeout="${timeout}s" 2>/dev/null || true
}

main() {
    echo "========================================"
    echo "  Lab bootstrap"
    echo "========================================"
    echo ""

    parse_args "$@"
    export PATH="${HOME}/.local/bin:${PATH}"

    "${SCRIPT_DIR}/check-versions.sh"

    detect_container_runtime
    print_lab_profile_hint

    if [[ "${RECREATE}" == "true" ]]; then
        log_step "Deleting existing cluster (if any)..."
        "${PROJECT_DIR}/cluster/stop.sh" --yes
    fi

    log_step "Kind cluster"
    "${PROJECT_DIR}/cluster/start.sh" --yes

    log_step "Istio (istioctl; injection webhook must exist before Bookinfo)"
    istioctl install -f "${PROJECT_DIR}/infrastructure/istio/istio-operator.yaml" -y
    kubectl apply -f "${PROJECT_DIR}/infrastructure/istio/telemetry.yaml"
    kubectl wait --for=condition=Available deployment/istiod -n istio-system --timeout=180s
    kubectl wait --for=condition=Available deployment/istio-ingressgateway -n istio-system --timeout=180s

    log_step "Argo CD + App of Apps"
    local argocd_args=(--skip-credentials)
    if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
        argocd_args+=(--with-observability)
    fi
    "${SCRIPT_DIR}/init-argocd.sh" "${argocd_args[@]}"

    log_step "Waiting for MetalLB"
    for _ in $(seq 1 36); do
        if kubectl get deploy -n metallb-system --no-headers 2>/dev/null | grep -q controller; then
            break
        fi
        sleep 5
    done
    kubectl wait --for=condition=Available deployment -n metallb-system --all --timeout=180s
    "${SCRIPT_DIR}/configure-metallb.sh"

    log_step "Waiting for Bookinfo"
    for _ in $(seq 1 36); do
        local ready
        ready="$(kubectl get pods -n bookinfo --no-headers 2>/dev/null | grep -c '2/2.*Running' || true)"
        if [[ "${ready}" -ge 6 ]]; then
            break
        fi
        sleep 5
    done

    if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
        log_step "Waiting for observability"
        for _ in $(seq 1 48); do
            if kubectl get deploy prometheus -n observability >/dev/null 2>&1 \
                && kubectl get deploy prometheus -n observability -o jsonpath='{.status.availableReplicas}' 2>/dev/null | grep -q '[1-9]'; then
                break
            fi
            sleep 5
        done
        wait_ns_ready observability 180
    fi

    echo ""
    log_info "Bootstrap complete."
    echo "  Bookinfo: http://localhost:30000/productpage"
    echo "  Argo CD:  ./scripts/port-forward.sh  → https://localhost:8081"
    if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
        echo "  Observability: ./scripts/observability-ui.sh"
    else
        echo "  Observability: not installed (re-run with --with-observability)"
    fi
    echo "  Validate: ./scripts/test-setup.sh --full"
    echo ""
}

main "$@"
