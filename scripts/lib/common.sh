# shellcheck shell=bash
# Shared constants, logging helpers, and kubectl/istioctl context guards for kind-istio scripts.

if [[ -n "${_KIND_ISTIO_COMMON_SH:-}" ]]; then
    return 0
fi
readonly _KIND_ISTIO_COMMON_SH=1

readonly CLUSTER_NAME="${CLUSTER_NAME:-istio-learning}"
readonly KUBE_CONTEXT="${KUBE_CONTEXT:-kind-${CLUSTER_NAME}}"

# Colors for terminal output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

log_step() {
    echo -e "${BLUE}[STEP]${NC} $1"
}

kind_context_exists() {
    command -v kubectl >/dev/null 2>&1 \
        && kubectl config get-contexts "${KUBE_CONTEXT}" >/dev/null 2>&1
}

require_kind_context() {
    if ! command -v kubectl >/dev/null 2>&1; then
        log_error "kubectl is not installed"
        exit 1
    fi

    if ! kind_context_exists; then
        log_error "kubectl context '${KUBE_CONTEXT}' does not exist."
        log_error "Refusing to run against an unrelated cluster context."
        log_error "Start the Kind cluster first: ./cluster/start.sh"
        exit 1
    fi
}

kctl() {
    kubectl --context "${KUBE_CONTEXT}" "$@"
}

ictl() {
    istioctl --context "${KUBE_CONTEXT}" "$@"
}
