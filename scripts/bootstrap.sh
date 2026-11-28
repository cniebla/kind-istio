#!/usr/bin/env bash
# Description: Idempotent Kind + Istio + Argo CD lab bring-up
# Usage: ./bootstrap.sh [--with-observability] [--recreate] [--ssh-key <path> | --token <token>]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"
readonly SCRIPT_DIR PROJECT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/container-runtime.sh
source "${SCRIPT_DIR}/lib/container-runtime.sh"
# shellcheck source=lib/lab-profile.sh
source "${SCRIPT_DIR}/lib/lab-profile.sh"

WITH_OBSERVABILITY=false
RECREATE=false
SKIP_CREDENTIALS=true
SSH_KEY_PATH=""
GITHUB_TOKEN=""
REPO_USERNAME=""
REPO_URL=""

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Idempotently brings up the Kind + Istio + Argo CD lab."
    echo "Reuses an existing Kind cluster unless --recreate is passed."
    echo "Default profile is lean (no Prometheus/Grafana/Kiali/Jaeger/Loki/Alloy)."
    echo ""
    echo "Options:"
    echo "  --with-observability   Deploy the optional observability Application"
    echo "  --recreate             Delete and recreate the Kind cluster first"
    echo "  --skip-credentials     Skip Argo CD repo credentials (default for public HTTPS)"
    echo "  --ssh-key <path>       Forward SSH private key to init-argocd.sh"
    echo "  --token <token>        Forward GitHub PAT to init-argocd.sh"
    echo "  --username <user>      Forward Git username to init-argocd.sh (with --token)"
    echo "  --repo-url <url>       Forward Git repo URL to init-argocd.sh"
    echo "  --help, -h             Show this help message"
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
            --ssh-key)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    log_error "--ssh-key requires a path argument"
                    exit 1
                fi
                SSH_KEY_PATH="$2"
                SKIP_CREDENTIALS=false
                shift 2
                ;;
            --token)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    log_error "--token requires a token argument"
                    exit 1
                fi
                GITHUB_TOKEN="$2"
                SKIP_CREDENTIALS=false
                shift 2
                ;;
            --username)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    log_error "--username requires a value"
                    exit 1
                fi
                REPO_USERNAME="$2"
                shift 2
                ;;
            --repo-url)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    log_error "--repo-url requires a URL argument"
                    exit 1
                fi
                REPO_URL="$2"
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

dump_namespace_diagnostics() {
    local ns="$1"
    log_error "Diagnostics for namespace '${ns}':"
    kctl get pods -n "${ns}" -o wide 2>&1 || true
    echo "" >&2
    log_error "Argo CD Applications:"
    kctl get applications -n argocd 2>&1 || true
}

wait_for_metallb_controller() {
    local attempts=36
    local i
    for (( i = 1; i <= attempts; i++ )); do
        if kctl get deploy -n metallb-system --no-headers 2>/dev/null | grep -q controller; then
            kctl wait --for=condition=Available deployment -n metallb-system --all --timeout=180s
            return 0
        fi
        sleep 5
    done

    log_error "Timed out waiting for MetalLB controller deployment in 'metallb-system'"
    dump_namespace_diagnostics metallb-system
    return 1
}

wait_for_bookinfo() {
    local attempts=36
    local i ready
    for (( i = 1; i <= attempts; i++ )); do
        ready="$(kctl get pods -n bookinfo --no-headers 2>/dev/null | grep -c '2/2.*Running' || true)"
        if [[ "${ready}" -ge 6 ]]; then
            return 0
        fi
        sleep 5
    done

    log_error "Timed out waiting for 6 Bookinfo pods (2/2 Running) in namespace 'bookinfo'"
    dump_namespace_diagnostics bookinfo
    return 1
}

wait_for_observability() {
    local attempts=48
    local i
    local prom_ready=false
    for (( i = 1; i <= attempts; i++ )); do
        if kctl get deploy prometheus -n observability >/dev/null 2>&1 \
            && kctl get deploy prometheus -n observability -o jsonpath='{.status.availableReplicas}' 2>/dev/null | grep -q '[1-9]'; then
            prom_ready=true
            break
        fi
        sleep 5
    done

    if [[ "${prom_ready}" != "true" ]]; then
        log_error "Timed out waiting for Prometheus deployment in namespace 'observability'"
        dump_namespace_diagnostics observability
        return 1
    fi

    if ! kctl wait --for=condition=Ready pods --all -n observability --timeout=180s; then
        log_error "Timed out waiting for all observability pods to become Ready"
        dump_namespace_diagnostics observability
        return 1
    fi
}

main() {
    parse_args "$@"

    echo "========================================"
    echo "  Lab bootstrap"
    echo "========================================"
    echo ""

    export PATH="${HOME}/.local/bin:${PATH}"

    "${SCRIPT_DIR}/check-versions.sh"

    detect_container_runtime
    print_lab_profile_hint

    if [[ "${RECREATE}" == "true" ]]; then
        log_step "Deleting existing cluster (if any)..."
        "${PROJECT_DIR}/cluster/stop.sh" --yes
    fi

    log_step "Kind cluster"
    "${PROJECT_DIR}/cluster/start.sh"
    require_kind_context

    log_step "Istio (istioctl; injection webhook must exist before Bookinfo)"
    ictl install -f "${PROJECT_DIR}/infrastructure/istio/istio-operator.yaml" -y
    kctl apply -f "${PROJECT_DIR}/infrastructure/istio/telemetry.yaml"
    kctl wait --for=condition=Available deployment/istiod -n istio-system --timeout=180s
    kctl wait --for=condition=Available deployment/istio-ingressgateway -n istio-system --timeout=180s

    log_step "Argo CD + App of Apps"
    local argocd_args=()
    if [[ -n "${SSH_KEY_PATH}" ]]; then
        argocd_args+=(--ssh-key "${SSH_KEY_PATH}")
    elif [[ -n "${GITHUB_TOKEN}" ]]; then
        argocd_args+=(--token "${GITHUB_TOKEN}")
    elif [[ "${SKIP_CREDENTIALS}" == "true" ]]; then
        argocd_args+=(--skip-credentials)
    fi
    if [[ -n "${REPO_USERNAME}" ]]; then
        argocd_args+=(--username "${REPO_USERNAME}")
    fi
    if [[ -n "${REPO_URL}" ]]; then
        argocd_args+=(--repo-url "${REPO_URL}")
    fi
    if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
        argocd_args+=(--with-observability)
    fi
    "${SCRIPT_DIR}/init-argocd.sh" "${argocd_args[@]}"

    log_step "Waiting for MetalLB"
    wait_for_metallb_controller
    "${SCRIPT_DIR}/configure-metallb.sh"

    log_step "Waiting for Bookinfo"
    wait_for_bookinfo

    if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
        log_step "Waiting for observability"
        wait_for_observability
    fi

    echo ""
    log_info "Bootstrap complete."
    echo "  Bookinfo: http://localhost:30000/productpage"
    echo "  Argo CD:  ./scripts/port-forward.sh  -> https://localhost:8081"
    if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
        echo "  Observability: ./scripts/observability-ui.sh"
    else
        echo "  Observability: not installed (re-run with --with-observability)"
    fi
    echo "  Validate: ./scripts/test-setup.sh --full"
    echo ""
}

main "$@"
