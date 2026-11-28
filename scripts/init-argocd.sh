#!/usr/bin/env bash
# Description: Install and initialize Argo CD with repository credentials and App of Apps
# Usage: ./init-argocd.sh [--ssh-key <path>] [--token <github-token>] [--username <user>] [--repo-url <url>] [--skip-credentials] [--with-observability]

set -euo pipefail

readonly ARGOCD_VERSION="v3.5.0"
readonly ARGOCD_MANIFEST="https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
readonly DEFAULT_REPO_URL_HTTPS="https://github.com/cniebla/kind-istio.git"
readonly DEFAULT_REPO_URL_SSH="git@github.com:cniebla/kind-istio.git"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "${SCRIPT_DIR}")"
readonly SCRIPT_DIR PROJECT_DIR
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

# Arguments
SSH_KEY_PATH=""
GITHUB_TOKEN=""
REPO_USERNAME="x-access-token"
REPO_URL=""
SKIP_CREDENTIALS=false
WITH_OBSERVABILITY=false

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  --ssh-key <path>         Path to SSH private key for Git"
    echo "  --token <token>          GitHub Personal Access Token"
    echo "  --username <user>        Git username for --token auth (default: x-access-token)"
    echo "  --repo-url <url>         Git repository URL (default: auto-detected from git remote origin)"
    echo "  --skip-credentials       Skip repo credentials (public HTTPS repo)"
    echo "  --with-observability     Apply the optional observability Application"
    echo "  --help, -h               Show this help message"
    echo ""
    echo "If no credentials are provided, the script prompts interactively."
    echo "Non-interactive runs (no TTY) skip credentials unless --ssh-key or --token is set."
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --ssh-key)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    log_error "--ssh-key requires a path argument"
                    exit 1
                fi
                SSH_KEY_PATH="$2"
                shift 2
                ;;
            --token)
                if [[ $# -lt 2 || -z "$2" ]]; then
                    log_error "--token requires a token argument"
                    exit 1
                fi
                GITHUB_TOKEN="$2"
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
            --skip-credentials)
                SKIP_CREDENTIALS=true
                shift
                ;;
            --with-observability)
                WITH_OBSERVABILITY=true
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

detect_repo_url() {
    local mode="$1" # ssh or https
    if [[ -n "${REPO_URL}" ]]; then
        echo "${REPO_URL}"
        return 0
    fi

    local origin=""
    origin="$(git -C "${PROJECT_DIR}" remote get-url origin 2>/dev/null || true)"
    if [[ -n "${origin}" ]]; then
        if [[ "${mode}" == "ssh" ]]; then
            # Convert https://github.com/owner/repo(.git) to git@github.com:owner/repo.git
            if [[ "${origin}" =~ ^https://github\.com/([^/]+/[^/]+?)(\.git)?$ ]]; then
                echo "git@github.com:${BASH_REMATCH[1]}.git"
                return 0
            fi
        else
            # Convert git@github.com:owner/repo(.git) to https://github.com/owner/repo.git
            if [[ "${origin}" =~ ^git@github\.com:([^/]+/[^/]+?)(\.git)?$ ]]; then
                echo "https://github.com/${BASH_REMATCH[1]}.git"
                return 0
            fi
        fi
        echo "${origin}"
        return 0
    fi

    if [[ "${mode}" == "ssh" ]]; then
        echo "${DEFAULT_REPO_URL_SSH}"
    else
        echo "${DEFAULT_REPO_URL_HTTPS}"
    fi
}

check_prerequisites() {
    log_step "Checking prerequisites..."

    require_kind_context

    if ! kctl cluster-info &> /dev/null; then
        log_error "Cannot connect to Kubernetes cluster (${KUBE_CONTEXT})"
        log_error "Make sure the cluster is running: ./cluster/start.sh"
        exit 1
    fi

    log_info "Prerequisites met (${KUBE_CONTEXT})"
}

install_argocd() {
    log_step "Installing Argo CD ${ARGOCD_VERSION}..."

    # Create namespace
    kctl apply -f "${PROJECT_DIR}/infrastructure/argocd/namespace.yaml"

    # Install Argo CD. Server-side apply is required: the ApplicationSet CRD
    # annotations exceed kubectl's last-applied-configuration size limit.
    log_info "Downloading and applying Argo CD manifest..."
    kctl apply --server-side --force-conflicts -n argocd -f "${ARGOCD_MANIFEST}"

    # Apply install info configmap
    kctl apply -f "${PROJECT_DIR}/infrastructure/argocd/install.yaml"

    # Cap Argo CD resource usage for the 16 GB lean profile and disable unused components
    log_info "Applying lean-profile resource limits to Argo CD workloads..."
    kctl -n argocd set resources deployment/argocd-server \
        --requests=cpu=50m,memory=128Mi --limits=cpu=500m,memory=256Mi
    kctl -n argocd set resources deployment/argocd-repo-server \
        --requests=cpu=50m,memory=128Mi --limits=cpu=500m,memory=512Mi
    kctl -n argocd set resources statefulset/argocd-application-controller \
        --requests=cpu=100m,memory=256Mi --limits=cpu=500m,memory=512Mi
    kctl -n argocd set resources deployment/argocd-redis \
        --requests=cpu=25m,memory=64Mi --limits=cpu=200m,memory=128Mi
    kctl -n argocd set resources deployment/argocd-applicationset-controller \
        --requests=cpu=25m,memory=64Mi --limits=cpu=200m,memory=128Mi
    # Dex SSO and Notifications are unused in this local lab
    kctl -n argocd scale deployment/argocd-dex-server deployment/argocd-notifications-controller --replicas=0

    log_info "Argo CD installed"
}

wait_for_argocd() {
    log_step "Waiting for Argo CD workloads to be ready..."

    # Use rollout status rather than `wait pods --all`, because applying
    # resource limits right after install.yaml replaces ReplicaSets and old
    # terminating pods cause `kubectl wait pods --all` to fail with NotFound.
    local deploy
    for deploy in argocd-server argocd-repo-server argocd-redis argocd-applicationset-controller; do
        kctl rollout status "deployment/${deploy}" -n argocd --timeout=300s
    done
    kctl rollout status statefulset/argocd-application-controller -n argocd --timeout=300s

    log_info "Argo CD is ready"
}

configure_repo_ssh() {
    local key_path="$1"
    local ssh_url
    ssh_url="$(detect_repo_url ssh)"

    log_step "Configuring repository with SSH key (${ssh_url})..."

    if [[ ! -f "${key_path}" ]]; then
        log_error "SSH key not found: ${key_path}"
        exit 1
    fi

    if grep -q 'repoURL: https://' "${PROJECT_DIR}/infrastructure/argocd/apps/root-app.yaml" 2>/dev/null; then
        log_warn "Argo CD Application manifests still reference an https:// repoURL."
        log_warn "Argo CD matches credentials by exact repoURL — update manifests to '${ssh_url}' (e.g. ./scripts/configure-fork.sh '${ssh_url}') for SSH auth to take effect."
    fi

    # Create the secret
    kctl create secret generic repo-creds \
        -n argocd \
        --from-file=sshPrivateKey="${key_path}" \
        --from-literal=url="${ssh_url}" \
        --from-literal=type=git \
        --dry-run=client -o yaml | kctl apply -f -

    # Label it as a repository secret
    kctl label secret repo-creds -n argocd \
        argocd.argoproj.io/secret-type=repository \
        --overwrite

    log_info "SSH repository credentials configured"
}

configure_repo_token() {
    local token="$1"
    local https_url
    https_url="$(detect_repo_url https)"

    log_step "Configuring repository with GitHub token (${https_url}, user=${REPO_USERNAME})..."

    # Create the secret
    kctl create secret generic repo-creds \
        -n argocd \
        --from-literal=url="${https_url}" \
        --from-literal=username="${REPO_USERNAME}" \
        --from-literal=password="${token}" \
        --from-literal=type=git \
        --dry-run=client -o yaml | kctl apply -f -

    # Label it as a repository secret
    kctl label secret repo-creds -n argocd \
        argocd.argoproj.io/secret-type=repository \
        --overwrite

    log_info "Token repository credentials configured"
}

prompt_credentials() {
    local detected_url
    detected_url="$(detect_repo_url https)"

    echo ""
    echo "Repository credentials for: ${detected_url}"
    echo ""
    echo "Choose authentication method:"
    echo "  1) SSH key"
    echo "  2) GitHub Personal Access Token (recommended for private HTTPS forks)"
    echo "  3) Skip (public HTTPS repository)"
    echo ""
    read -r -p "Enter choice [1-3]: " choice

    case $choice in
        1)
            read -r -p "Enter path to SSH private key [${HOME}/.ssh/id_ed25519]: " key_path
            key_path="${key_path:-${HOME}/.ssh/id_ed25519}"
            configure_repo_ssh "${key_path}"
            ;;
        2)
            read -r -s -p "Enter GitHub Personal Access Token: " token
            echo ""
            configure_repo_token "${token}"
            ;;
        3)
            log_warn "Skipping credential configuration"
            ;;
        *)
            log_error "Invalid choice"
            exit 1
            ;;
    esac
}

apply_root_application() {
    log_step "Applying scoped AppProject (kind-istio) and root Application..."

    kctl apply -f "${PROJECT_DIR}/infrastructure/argocd/project.yaml"
    kctl apply -f "${PROJECT_DIR}/infrastructure/argocd/apps/root-app.yaml"

    log_info "AppProject and root Application created"
}

show_access_info() {
    echo ""
    echo "========================================"
    echo "  Argo CD Installation Complete!"
    echo "========================================"
    echo ""
    echo "Admin Credentials:"
    echo "  Username: admin"
    echo "  Password: run ./scripts/get-argocd-password.sh"
    echo ""
    echo "Access the Argo CD UI:"
    echo "  1. Run: ./scripts/port-forward.sh"
    echo "  2. Open: https://localhost:8081"
    echo ""
    echo "Or use kubectl port-forward directly:"
    echo "  kubectl --context ${KUBE_CONTEXT} port-forward svc/argocd-server -n argocd 8081:443"
    echo ""
    echo "Argo CD CLI login (keeps password out of shell history):"
    # shellcheck disable=SC2016
    echo '  argocd login localhost:8081 --username admin --password "$(./scripts/get-argocd-password.sh --raw)" --insecure'
    echo ""
}

main() {
    parse_args "$@"

    echo "========================================"
    echo "  Argo CD Initialization"
    echo "========================================"
    echo ""

    check_prerequisites
    install_argocd
    wait_for_argocd

    # Configure repository credentials
    if [[ -n "${SSH_KEY_PATH}" ]]; then
        configure_repo_ssh "${SSH_KEY_PATH}"
    elif [[ -n "${GITHUB_TOKEN}" ]]; then
        configure_repo_token "${GITHUB_TOKEN}"
    elif [[ "${SKIP_CREDENTIALS}" == "true" ]] || [[ ! -t 0 ]]; then
        log_warn "Skipping credential configuration (public HTTPS repo)"
        log_warn "Private forks can re-run with --ssh-key or --token"
    else
        prompt_credentials
    fi

    apply_root_application

    if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
        log_step "Applying optional observability Application..."
        kctl apply -f "${PROJECT_DIR}/infrastructure/argocd/optional/observability-app.yaml"
        log_info "Observability Application created (syncs from Git HEAD)"
    else
        log_info "Lean profile: observability not installed (pass --with-observability)"
    fi

    show_access_info
}

main "$@"
