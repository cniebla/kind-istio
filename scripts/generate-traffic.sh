#!/usr/bin/env bash
# Description: Generate HTTP traffic against Bookinfo to populate Kiali, Jaeger, and Grafana
# Usage: ./generate-traffic.sh [--count <N>] [--delay <seconds>] [--url <url>]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

COUNT=30
DELAY="0.5"
TARGET_URL=""

# Traffic counters (script-scoped so EXIT trap can read them under set -u)
TOTAL=0
OK=0
ERR=0
V1=0
V2=0
V3=0

print_summary() {
    echo ""
    echo "----------------------------------------"
    log_info "Traffic summary (${TOTAL} request(s)):"
    echo "  HTTP 200: ${OK} | Errors: ${ERR}"
    echo "  Reviews observed: v1 (no stars)=${V1}, v2 (black stars)=${V2}, v3 (red stars)=${V3}"
}

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Sends repeated HTTP requests to Bookinfo /productpage so Kiali Traffic Graph,"
    echo "Jaeger traces, and Grafana Mesh dashboards populate during demos."
    echo "Also tallies observed reviews versions (v1 no stars, v2 black stars, v3 red stars)."
    echo ""
    echo "Options:"
    echo "  --count <N>        Number of requests (default: ${COUNT}; 0 = run until Ctrl+C)"
    echo "  --delay <seconds>  Pause between requests (default: ${DELAY})"
    echo "  --url <url>        Explicit Bookinfo URL (default: auto-detect gateway / localhost:30000)"
    echo "  --help, -h         Show this help message"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --count)
                if [[ $# -lt 2 || ! "$2" =~ ^[0-9]+$ ]]; then
                    log_error "--count requires a non-negative integer"
                    exit 1
                fi
                COUNT="$2"
                shift 2
                ;;
            --delay)
                if [[ $# -lt 2 || ! "$2" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
                    log_error "--delay requires a numeric duration in seconds"
                    exit 1
                fi
                DELAY="$2"
                shift 2
                ;;
            --url)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    log_error "--url requires a URL"
                    exit 1
                fi
                TARGET_URL="$2"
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

detect_url() {
    if [[ -n "${TARGET_URL}" ]]; then
        echo "${TARGET_URL}"
        return 0
    fi

    local candidates=()
    if kind_context_exists; then
        local gw_ip=""
        gw_ip="$(kctl get svc istio-ingressgateway -n istio-system \
            -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
        if [[ -n "${gw_ip}" ]]; then
            candidates+=("http://${gw_ip}/productpage")
        fi
    fi
    candidates+=("http://127.0.0.1:30000/productpage" "http://127.0.0.1:8888/productpage")

    local url code
    for url in "${candidates[@]}"; do
        code="$(curl -s -o /dev/null -w "%{http_code}" --max-time 3 "${url}" 2>/dev/null || echo "000")"
        if [[ "${code}" == "200" ]]; then
            echo "${url}"
            return 0
        fi
    done

    log_error "Could not reach Bookinfo on any default endpoint (MetalLB IP, :30000, :8888)"
    log_error "Pass an explicit --url or verify the cluster with ./scripts/test-setup.sh --full"
    exit 1
}

main() {
    parse_args "$@"

    if ! command -v curl >/dev/null 2>&1; then
        log_error "curl is required"
        exit 1
    fi

    local url
    url="$(detect_url)"

    trap print_summary EXIT

    log_info "Sending traffic to ${url} (count=${COUNT}, delay=${DELAY}s)..."
    if [[ "${COUNT}" -eq 0 ]]; then
        log_warn "Running continuously — press Ctrl+C to stop"
    fi

    local body code
    while [[ "${COUNT}" -eq 0 || "${TOTAL}" -lt "${COUNT}" ]]; do
        TOTAL=$((TOTAL + 1))
        body="$(curl -s -w '\n%{http_code}' --max-time 5 "${url}" 2>/dev/null || printf '\n000')"
        code="${body##*$'\n'}"

        if [[ "${code}" == "200" ]]; then
            OK=$((OK + 1))
            if grep -qE 'text-red-500|color="red"' <<< "${body}"; then
                V3=$((V3 + 1))
            elif grep -qE 'text-black-500|color="black"' <<< "${body}"; then
                V2=$((V2 + 1))
            else
                V1=$((V1 + 1))
            fi
        else
            ERR=$((ERR + 1))
        fi

        if (( TOTAL % 10 == 0 )) || [[ "${COUNT}" -ne 0 && "${TOTAL}" -eq "${COUNT}" ]]; then
            printf '  progress: %d sent (ok=%d err=%d | v1=%d v2=%d v3=%d)\n' \
                "${TOTAL}" "${OK}" "${ERR}" "${V1}" "${V2}" "${V3}"
        fi

        if [[ "${COUNT}" -eq 0 || "${TOTAL}" -lt "${COUNT}" ]]; then
            sleep "${DELAY}"
        fi
    done
}

main "$@"
