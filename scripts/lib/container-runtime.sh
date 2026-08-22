# Shared container-runtime detection for Kind scripts.
# Prefers Podman 6+ (documented lab runtime), then Docker. Older Podman is a
# last resort so hosts with only Podman 4.x still work.

_podman_major_version() {
    local version
    version="$(podman version --format '{{.Client.Version}}' 2>/dev/null || true)"
    echo "${version%%.*}"
}

detect_container_runtime() {
    local podman_major=""
    local podman_ready=false

    if command -v podman >/dev/null 2>&1 && podman info >/dev/null 2>&1; then
        podman_ready=true
        podman_major="$(_podman_major_version)"
    fi

    if [[ "${podman_ready}" == "true" ]] && [[ "${podman_major}" =~ ^[0-9]+$ ]] && (( podman_major >= 6 )); then
        CONTAINER_RUNTIME="podman"
    elif command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
        CONTAINER_RUNTIME="docker"
    elif [[ "${podman_ready}" == "true" ]]; then
        CONTAINER_RUNTIME="podman"
    else
        CONTAINER_RUNTIME=""
        return 1
    fi

    case "${CONTAINER_RUNTIME}" in
        podman) export KIND_EXPERIMENTAL_PROVIDER=podman ;;
        docker) export KIND_EXPERIMENTAL_PROVIDER=docker ;;
    esac
    return 0
}

container_network_inspect() {
    local network="${1:?network name required}"
    "${CONTAINER_RUNTIME}" network inspect "${network}" \
        --format '{{range .IPAM.Config}}{{println .Subnet}}{{end}}'
}

# kind 0.32 + podman 6: `kind get clusters` breaks (Labels is a slice, not a map).
# `kind get nodes --name` still works.
kind_cluster_exists() {
    local name="${1:?cluster name required}"
    kind get nodes --name "${name}" 2>/dev/null | grep -q .
}
