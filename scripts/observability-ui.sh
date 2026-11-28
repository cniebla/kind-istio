#!/usr/bin/env bash
# Description: Start port forwarding for observability UIs (all or selected services)
# Usage: ./observability-ui.sh [--prometheus] [--grafana] [--kiali] [--jaeger] [--loki]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

# Port configuration
PROMETHEUS_PORT=9091
GRAFANA_PORT=3000
KIALI_PORT=20001
JAEGER_PORT=16686
LOKI_PORT=3100
readonly OBS_NS="observability"

# Selected services (empty = all)
declare -a SELECTED=()
# Track background PIDs
declare -a PIDS=()

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Options (combinable; omit all to forward every observability UI):"
    echo "  --prometheus  Forward Prometheus (port ${PROMETHEUS_PORT})"
    echo "  --grafana     Forward Grafana (port ${GRAFANA_PORT})"
    echo "  --kiali       Forward Kiali (port ${KIALI_PORT})"
    echo "  --jaeger      Forward Jaeger (port ${JAEGER_PORT})"
    echo "  --loki        Forward Loki (port ${LOKI_PORT})"
    echo "  --help, -h    Show this help message"
    echo ""
    echo "URLs:"
    echo "  Prometheus:  http://localhost:${PROMETHEUS_PORT}/query"
    echo "  Grafana:     http://localhost:${GRAFANA_PORT}"
    echo "  Kiali:       http://localhost:${KIALI_PORT}/kiali/"
    echo "  Jaeger:      http://localhost:${JAEGER_PORT}/jaeger/"
    echo "  Loki:        http://localhost:${LOKI_PORT}/ready"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --prometheus)
                SELECTED+=(prometheus)
                shift
                ;;
            --grafana)
                SELECTED+=(grafana)
                shift
                ;;
            --kiali)
                SELECTED+=(kiali)
                shift
                ;;
            --jaeger)
                SELECTED+=(jaeger)
                shift
                ;;
            --loki)
                SELECTED+=(loki)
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

cleanup() {
    if [[ ${#PIDS[@]} -gt 0 ]]; then
        log_info "Stopping port-forwards..."
        local pid
        for pid in "${PIDS[@]}"; do
            kill "${pid}" 2>/dev/null || true
        done
    fi
}

check_port_available() {
    local port="$1"
    local name="$2"
    if command -v lsof >/dev/null 2>&1; then
        if lsof -iTCP:"${port}" -sTCP:LISTEN -P -n >/dev/null 2>&1; then
            log_error "Port ${port} (for ${name}) is already in use locally"
            return 1
        fi
    elif command -v ss >/dev/null 2>&1; then
        if ss -tln 2>/dev/null | grep -qE "[:.]${port}[[:space:]]"; then
            log_error "Port ${port} (for ${name}) is already in use locally"
            return 1
        fi
    fi
    return 0
}

check_pod_ready() {
    local label="$1"
    kctl get pods -n "${OBS_NS}" -l "${label}" \
        -o jsonpath='{range .items[*]}{range .status.conditions[?(@.type=="Ready")]}{.status}{"\n"}{end}{end}' \
        2>/dev/null | grep -q '^True$'
}

forward_prometheus() {
    if ! check_pod_ready "app.kubernetes.io/name=prometheus"; then
        log_error "Prometheus pod is not Ready"
        return 1
    fi
    check_port_available "${PROMETHEUS_PORT}" "Prometheus" || return 1
    log_info "Prometheus: http://localhost:${PROMETHEUS_PORT}/query"
    kctl port-forward -n "${OBS_NS}" svc/prometheus "${PROMETHEUS_PORT}:9090" &
    PIDS+=($!)
}

forward_grafana() {
    if ! check_pod_ready "app.kubernetes.io/name=grafana"; then
        log_error "Grafana pod is not Ready"
        return 1
    fi
    check_port_available "${GRAFANA_PORT}" "Grafana" || return 1
    log_info "Grafana:    http://localhost:${GRAFANA_PORT}"
    kctl port-forward -n "${OBS_NS}" svc/grafana "${GRAFANA_PORT}:3000" &
    PIDS+=($!)
}

forward_kiali() {
    if ! check_pod_ready "app.kubernetes.io/name=kiali"; then
        log_error "Kiali pod is not Ready"
        return 1
    fi
    check_port_available "${KIALI_PORT}" "Kiali" || return 1
    log_info "Kiali:      http://localhost:${KIALI_PORT}/kiali/"
    kctl port-forward -n "${OBS_NS}" svc/kiali "${KIALI_PORT}:20001" &
    PIDS+=($!)
}

forward_jaeger() {
    if ! check_pod_ready "app=jaeger"; then
        log_error "Jaeger pod is not Ready"
        return 1
    fi
    check_port_available "${JAEGER_PORT}" "Jaeger" || return 1
    log_info "Jaeger:     http://localhost:${JAEGER_PORT}/jaeger/"
    kctl port-forward -n "${OBS_NS}" svc/tracing "${JAEGER_PORT}:80" &
    PIDS+=($!)
}

forward_loki() {
    if ! check_pod_ready "app.kubernetes.io/name=loki"; then
        log_error "Loki pod is not Ready"
        return 1
    fi
    check_port_available "${LOKI_PORT}" "Loki" || return 1
    log_info "Loki:       http://localhost:${LOKI_PORT}/ready"
    kctl port-forward -n "${OBS_NS}" svc/loki "${LOKI_PORT}:3100" &
    PIDS+=($!)
}

main() {
    parse_args "$@"

    echo "========================================"
    echo "  Observability UIs (${KUBE_CONTEXT})"
    echo "========================================"
    echo ""

    require_kind_context

    if ! kctl get namespace "${OBS_NS}" >/dev/null 2>&1; then
        log_error "Namespace '${OBS_NS}' not found in context '${KUBE_CONTEXT}'"
        log_error "Deploy observability first: ./scripts/bootstrap.sh --with-observability"
        exit 1
    fi

    trap cleanup EXIT

    local forward_all_mode=false
    if [[ ${#SELECTED[@]} -eq 0 ]]; then
        forward_all_mode=true
        SELECTED=(prometheus grafana kiali jaeger loki)
        log_info "Starting all observability port-forwards..."
        echo ""
    fi

    local svc
    local failed=0
    for svc in "${SELECTED[@]}"; do
        case "${svc}" in
            prometheus) forward_prometheus || failed=1 ;;
            grafana)    forward_grafana || failed=1 ;;
            kiali)      forward_kiali || failed=1 ;;
            jaeger)     forward_jaeger || failed=1 ;;
            loki)       forward_loki || failed=1 ;;
        esac
    done

    if [[ ${#PIDS[@]} -eq 0 ]]; then
        log_error "No observability port-forwards could be started"
        exit 1
    fi

    if [[ "${forward_all_mode}" != "true" && "${failed}" -ne 0 ]]; then
        log_warn "One or more requested services could not be forwarded (see errors above)"
    fi

    echo ""
    log_warn "Press Ctrl+C to stop"
    echo ""

    wait
}

main "$@"
