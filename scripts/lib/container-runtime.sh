# shellcheck shell=bash
# Shared container-runtime detection for Kind scripts.
# Prefers Podman 6+ (documented lab runtime), then Docker. Older Podman is a
# last resort so hosts with only Podman 4.x still work.

if [[ -n "${_KIND_ISTIO_CONTAINER_RUNTIME_SH:-}" ]]; then
    return 0
fi
readonly _KIND_ISTIO_CONTAINER_RUNTIME_SH=1

CONTAINER_RUNTIME="${CONTAINER_RUNTIME:-}"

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

# Print subnets (one per line) for the named container network.
# Supports Docker (.IPAM.Config) and Podman netavark (.Subnets / JSON fallback).
container_network_inspect() {
    local network="${1:?network name required}"
    local output=""

    case "${CONTAINER_RUNTIME}" in
        docker)
            output="$("${CONTAINER_RUNTIME}" network inspect "${network}" \
                --format '{{range .IPAM.Config}}{{println .Subnet}}{{end}}' 2>/dev/null || true)"
            ;;
        podman)
            # Podman 4/5/6 (netavark) exposes .Subnets; guard against versions returning empty/JSON.
            output="$("${CONTAINER_RUNTIME}" network inspect "${network}" \
                --format '{{range .Subnets}}{{println .Subnet}}{{end}}' 2>/dev/null || true)"
            if [[ -z "${output//[[:space:]]/}" || "${output}" == *"<no value>"* ]]; then
                local raw_json
                raw_json="$("${CONTAINER_RUNTIME}" network inspect "${network}" --format json 2>/dev/null || true)"
                if [[ -n "${raw_json}" ]]; then
                    output="$(printf '%s\n' "${raw_json}" \
                        | grep -oE '"[Ss]ubnet"[[:space:]]*:[[:space:]]*"[^"]+"' \
                        | sed -E 's/.*"([^"]+)"$/\1/' || true)"
                fi
            fi
            ;;
        *)
            return 1
            ;;
    esac

    printf '%s\n' "${output}" | sed '/^[[:space:]]*$/d'
}

# Returns 0 if any container (running or stopped) is attached to the network.
container_network_in_use() {
    local network="${1:?network name required}"
    local attached=""

    case "${CONTAINER_RUNTIME}" in
        podman)
            attached="$(podman ps -a --filter "network=${network}" -q 2>/dev/null || true)"
            ;;
        docker)
            attached="$(docker ps -a --filter "network=${network}" -q 2>/dev/null || true)"
            if [[ -z "${attached}" ]]; then
                attached="$(docker network inspect "${network}" --format '{{range .Containers}}{{.Name}}{{end}}' 2>/dev/null || true)"
            fi
            ;;
        *)
            return 1
            ;;
    esac

    [[ -n "${attached}" ]]
}

# kind 0.32 + podman 6: `kind get clusters` breaks (Labels is a slice, not a map).
# `kind get nodes --name` still works.
kind_cluster_exists() {
    local name="${1:?cluster name required}"
    kind get nodes --name "${name}" 2>/dev/null | grep -q .
}
