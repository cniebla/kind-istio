# shellcheck shell=bash
# Lab profile helpers. Lean is the default. Observability is never auto-enabled.
# Host RAM is a hint only: on macOS the Podman/Docker VM is the real limit.

if [[ -n "${_KIND_ISTIO_LAB_PROFILE_SH:-}" ]]; then
    return 0
fi
readonly _KIND_ISTIO_LAB_PROFILE_SH=1

HOST_MEM_GIB=""
ENGINE_MEM_GIB=""

_bytes_to_gib() {
    local bytes="${1:-0}"
    if [[ -z "${bytes}" || "${bytes}" == "0" ]]; then
        echo 0
        return
    fi
    echo $((bytes / 1024 / 1024 / 1024))
}

detect_host_mem_gib() {
    local kb=""
    if [[ -r /proc/meminfo ]]; then
        kb="$(awk '/MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || true)"
        if [[ -n "${kb}" && "${kb}" =~ ^[0-9]+$ ]]; then
            HOST_MEM_GIB=$((kb / 1024 / 1024))
            return
        fi
    fi

    # macOS fallback via sysctl
    if command -v sysctl >/dev/null 2>&1; then
        local bytes=""
        bytes="$(sysctl -n hw.memsize 2>/dev/null || true)"
        if [[ -n "${bytes}" && "${bytes}" =~ ^[0-9]+$ ]]; then
            HOST_MEM_GIB="$(_bytes_to_gib "${bytes}")"
            return
        fi
    fi

    HOST_MEM_GIB=""
}

detect_engine_mem_gib() {
    ENGINE_MEM_GIB=""
    if [[ "${CONTAINER_RUNTIME:-}" == "podman" ]]; then
        ENGINE_MEM_GIB="$(_bytes_to_gib "$(podman info --format '{{.Host.MemTotal}}' 2>/dev/null || echo 0)")"
    elif [[ "${CONTAINER_RUNTIME:-}" == "docker" ]]; then
        ENGINE_MEM_GIB="$(_bytes_to_gib "$(docker info --format '{{.MemTotal}}' 2>/dev/null || echo 0)")"
    fi
}

# Prints a profile hint. Never returns a "should enable observability" decision.
print_lab_profile_hint() {
    detect_host_mem_gib
    detect_engine_mem_gib
    echo ""
    echo "Lab profile: lean (Kind + Istio + Argo CD + MetalLB + Bookinfo)"
    echo "  Observability (~3.5 GiB) is opt-in: pass --with-observability"
    if [[ -n "${HOST_MEM_GIB}" ]]; then
        echo "  Host memory: ~${HOST_MEM_GIB} GiB"
    fi
    if [[ -n "${ENGINE_MEM_GIB}" && "${ENGINE_MEM_GIB}" -gt 0 ]]; then
        echo "  Container engine memory: ~${ENGINE_MEM_GIB} GiB"
    fi
    if [[ "${HOST_MEM_GIB:-0}" -ge 28 && "${ENGINE_MEM_GIB:-0}" -ge 8 ]]; then
        echo "  Hint: this host looks able to run the full stack (--with-observability)"
    elif [[ "${HOST_MEM_GIB:-0}" -gt 0 && "${HOST_MEM_GIB}" -lt 24 ]]; then
        echo "  Hint: stay on the lean profile (16 GB class host / small VM)"
    fi
    echo ""
}
