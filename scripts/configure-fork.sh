#!/usr/bin/env bash
# Description: Retarget Argo CD Application and AppProject repoURLs (and optional targetRevision) for a fork
# Usage: ./configure-fork.sh [--detect | <repo-url>] [--revision <ref>] [--dry-run]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"
readonly SCRIPT_DIR PROJECT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

TARGET_URL=""
TARGET_REVISION=""
DETECT_ORIGIN=false
DRY_RUN=false

readonly TARGET_FILES=(
    "infrastructure/argocd/project.yaml"
    "infrastructure/argocd/apps/root-app.yaml"
    "infrastructure/argocd/apps/bookinfo-app.yaml"
    "infrastructure/argocd/apps/istio-telemetry-app.yaml"
    "infrastructure/argocd/apps/metallb-config-app.yaml"
    "infrastructure/argocd/optional/observability-app.yaml"
)

usage() {
    echo "Usage: $0 [--detect | <repo-url>] [OPTIONS]"
    echo ""
    echo "Updates Git repoURL across Argo CD manifests (leaving the MetalLB Helm repo untouched)"
    echo "so Argo CD syncs from your fork or branch."
    echo ""
    echo "Options:"
    echo "  --detect             Auto-detect repo URL from 'git remote get-url origin'"
    echo "  --revision <ref>     Also update targetRevision (e.g. main, HEAD, feature/my-lab)"
    echo "  --dry-run            Show planned changes without modifying files"
    echo "  --help, -h           Show this help message"
    echo ""
    echo "Examples:"
    echo "  $0 https://github.com/your-org/kind-istio.git"
    echo "  $0 --detect --revision feature/my-experiment"
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --detect)
                DETECT_ORIGIN=true
                shift
                ;;
            --revision)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    log_error "--revision requires a branch, tag, or HEAD"
                    exit 1
                fi
                TARGET_REVISION="$2"
                shift 2
                ;;
            --dry-run)
                DRY_RUN=true
                shift
                ;;
            --help|-h)
                usage
                exit 0
                ;;
            -*)
                log_error "Unknown option: $1"
                usage
                exit 1
                ;;
            *)
                if [[ -n "${TARGET_URL}" ]]; then
                    log_error "Unexpected argument: $1"
                    usage
                    exit 1
                fi
                TARGET_URL="$1"
                shift
                ;;
        esac
    done

    if [[ "${DETECT_ORIGIN}" == "true" ]]; then
        TARGET_URL="$(git -C "${PROJECT_DIR}" remote get-url origin 2>/dev/null || true)"
        if [[ -z "${TARGET_URL}" ]]; then
            log_error "Could not detect 'origin' git remote URL"
            exit 1
        fi
    fi

    if [[ -z "${TARGET_URL}" ]]; then
        log_error "Provide a repository URL or pass --detect"
        usage
        exit 1
    fi
}

update_file() {
    local rel="$1"
    local file="${PROJECT_DIR}/${rel}"

    if [[ ! -f "${file}" ]]; then
        log_warn "File not found (skipping): ${rel}"
        return 0
    fi

    local tmp
    tmp="$(mktemp)"

    # Replace Git repoURL / AppProject sourceRepos entry (never touch metallb Helm repo)
    awk -v url="${TARGET_URL}" -v rev="${TARGET_REVISION}" '
        /metallb\.github\.io/ { print; next }
        /^[[:space:]]*repoURL:[[:space:]]*/ {
            sub(/repoURL:[[:space:]]*.*/, "repoURL: " url)
            print
            next
        }
        /^[[:space:]]*-[[:space:]]*(https?:\/\/|git@).*kind-istio(\.git)?[[:space:]]*$/ {
            sub(/(https?:\/\/|git@).*$/, url)
            print
            next
        }
        rev != "" && /^[[:space:]]*targetRevision:[[:space:]]*/ {
            sub(/targetRevision:[[:space:]]*.*/, "targetRevision: " rev)
            print
            next
        }
        { print }
    ' "${file}" > "${tmp}"

    if cmp -s "${file}" "${tmp}"; then
        rm -f "${tmp}"
        log_info "No change: ${rel}"
        return 0
    fi

    if [[ "${DRY_RUN}" == "true" ]]; then
        log_info "[dry-run] Would update: ${rel}"
        diff -u "${file}" "${tmp}" || true
        rm -f "${tmp}"
    else
        mv "${tmp}" "${file}"
        log_info "Updated: ${rel}"
    fi
}

main() {
    parse_args "$@"

    echo "========================================"
    echo "  Configure Fork for Argo CD"
    echo "========================================"
    echo ""
    log_info "Target repoURL: ${TARGET_URL}"
    if [[ -n "${TARGET_REVISION}" ]]; then
        log_info "Target revision: ${TARGET_REVISION}"
    fi
    echo ""

    local rel
    for rel in "${TARGET_FILES[@]}"; do
        update_file "${rel}"
    done

    echo ""
    if [[ "${DRY_RUN}" == "true" ]]; then
        log_info "Dry run complete (no files modified)."
    else
        log_info "Done. Review changes with 'git diff', then commit and push before Argo CD syncs."
    fi
}

main "$@"
