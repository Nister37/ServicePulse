#!/usr/bin/env bash
# infra/deploy.sh — Provision a GCP VM and deploy the ServicePulse Docker Compose stack.
#
# What this script does:
#   1. Creates a firewall rule allowing ports 80 and 443 (idempotent).
#   2. Creates an e2-small VM on Ubuntu 24.04 LTS (idempotent).
#   3. Updates the FreeDNS records to the VM's public IP.
#   4. Installs Docker on the VM.
#   5. Uploads the project and starts the Docker Compose stack.
#   6. Waits for Caddy to serve TLS (either fresh certificate or pre-loaded from caddy/data/).
#   7. Downloads the certificate data back for local evaluation.
#
# Usage:
#   ./infra/deploy.sh
#
# Required environment variables (set in .env at the project root):
#   GCP_PROJECT_ID          -- GCP project ID (e.g. my-gcp-project-123)
#   FREEDNS_UPDATE_TOKENS   -- Two comma-separated FreeDNS tokens, one per subdomain
#
# Optional environment variables (safe defaults provided):
#   GCP_ZONE         -- default: europe-west1-b
#   VM_NAME          -- default: pr-servicepulse-vm

set -euo pipefail

# ---- Resolve project root and load .env --------------------------------------
# Must happen before the configuration block so variables from .env are available.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

ENV_FILE="${PROJECT_ROOT}/.env"
if [[ -f "${ENV_FILE}" ]]; then
    # Strip Windows CRLF (\r) before sourcing — .env files edited on Windows often
    # have carriage returns that cause variables to be set with a trailing \r,
    # making them appear unset or malformed to downstream tools like gcloud.
    set -a
    # shellcheck source=/dev/null
    source <(sed 's/\r//' "${ENV_FILE}")
    set +a
else
    echo "[WARN] .env not found at ${ENV_FILE} — required variables must be exported manually."
fi

# ---- Configuration -----------------------------------------------------------

GCP_PROJECT_ID="${GCP_PROJECT_ID:?Error: GCP_PROJECT_ID is not set. Add it to .env or export it.}"
GCP_ZONE="${GCP_ZONE:-europe-west1-b}"
VM_NAME="${VM_NAME:-pr-servicepulse-vm}"
MACHINE_TYPE="e2-small"
IMAGE_FAMILY="ubuntu-2404-lts-amd64"
IMAGE_PROJECT="ubuntu-os-cloud"
DISK_SIZE="10GB"
FIREWALL_RULE="pr-allow-http-https"
NETWORK_TAG="pr-http-https"
FREEDNS_UPDATE_URL="https://freedns.afraid.org/dynamic/update.php"
FREEDNS_UPDATE_TOKENS="${FREEDNS_UPDATE_TOKENS:-T3JjcE1Vc09oaEFqb2FLdGtIZ3hEelkwOjI2MDA0OTYy}"

# Resolve project folder name for remote path construction
PROJECT_FOLDER="$(basename "${PROJECT_ROOT}")"
REMOTE_APP_DIR="~/${PROJECT_FOLDER}"

# ---- Output helpers ----------------------------------------------------------

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

step() { echo -e "\n${CYAN}[STEP] $*${NC}"; }
ok()   { echo -e "${GREEN}[OK]   $*${NC}"; }
warn() { echo -e "${YELLOW}[WARN] $*${NC}"; }
err()  { echo -e "${RED}[ERR]  $*${NC}" >&2; exit 1; }

# ---- Step functions ----------------------------------------------------------

check_prerequisites() {
    step "Checking prerequisites"
    command -v gcloud &>/dev/null \
        || err "gcloud CLI not found. Install: https://cloud.google.com/sdk/docs/install"
    command -v curl &>/dev/null \
        || err "curl not found. Install curl or run this script from Git Bash/WSL."
    gcloud auth print-access-token &>/dev/null \
        || err "Not authenticated. Run: gcloud auth login"
    ok "gcloud and curl are available"
}

configure_project() {
    step "Setting GCP project to '${GCP_PROJECT_ID}'"
    gcloud config set project "${GCP_PROJECT_ID}" --quiet
    # Enable Compute Engine API -- safe to call if already enabled
    gcloud services enable compute.googleapis.com --quiet
    ok "Project configured"
}

create_firewall_rule() {
    step "Firewall rule '${FIREWALL_RULE}'"
    if gcloud compute firewall-rules describe "${FIREWALL_RULE}" --quiet &>/dev/null; then
        warn "Firewall rule already exists -- skipping"
    else
        gcloud compute firewall-rules create "${FIREWALL_RULE}" \
            --allow tcp:80,tcp:443 \
            --target-tags "${NETWORK_TAG}" \
            --description "Allow HTTP and HTTPS traffic for ServicePulse" \
            --quiet
        ok "Firewall rule created"
    fi
}

create_vm() {
    step "VM '${VM_NAME}'"
    if gcloud compute instances describe "${VM_NAME}" --zone="${GCP_ZONE}" --quiet &>/dev/null; then
        warn "VM already exists -- skipping creation"
    else
        gcloud compute instances create "${VM_NAME}" \
            --zone="${GCP_ZONE}" \
            --machine-type="${MACHINE_TYPE}" \
            --image-family="${IMAGE_FAMILY}" \
            --image-project="${IMAGE_PROJECT}" \
            --boot-disk-size="${DISK_SIZE}" \
            --tags="${NETWORK_TAG}" \
            --quiet
        ok "VM created"

        step "Waiting for VM SSH to become available"
        local retries=18
        until gcloud compute ssh "${VM_NAME}" \
                --zone="${GCP_ZONE}" \
                --command="echo ready" \
                --quiet &>/dev/null; do
            retries=$((retries - 1))
            [[ ${retries} -eq 0 ]] && err "VM did not accept SSH within 90 seconds"
            echo "  Waiting... (${retries} retries left)"
            sleep 5
        done
        ok "VM is reachable via SSH"
    fi
}

get_vm_external_ip() {
    local external_ip
    external_ip=$(gcloud compute instances describe "${VM_NAME}" \
        --zone="${GCP_ZONE}" \
        --format="get(networkInterfaces[0].accessConfigs[0].natIP)" \
        --quiet)

    [[ -n "${external_ip}" ]] || err "Could not determine external IP for VM '${VM_NAME}'"
    echo "${external_ip}"
}

update_freedns() {
    local target_ip="${1:?target IP is required}"
    local normalized_tokens="${FREEDNS_UPDATE_TOKENS//,/ }"
    local token_count=0

    step "Updating FreeDNS records to ${target_ip}"

    for token in ${normalized_tokens}; do
        local response
        token_count=$((token_count + 1))

        if ! response=$(curl -fsS --max-time 30 "${FREEDNS_UPDATE_URL}?${token}&address=${target_ip}" 2>&1); then
            err "FreeDNS update failed: ${response}"
        fi

        [[ -z "${response}" ]] || echo "  ${response}"
    done

    [[ ${token_count} -gt 0 ]] || err "No FreeDNS update tokens configured"

    # Two subdomains are registered (app + adminer), so two tokens are required.
    if [[ ${token_count} -lt 2 ]]; then
        warn "Only ${token_count} FreeDNS token(s) found — expected 2 (one per subdomain)."
        warn "Set FREEDNS_UPDATE_TOKENS=app-token,adminer-token in .env to update both records."
    fi

    ok "FreeDNS updated (${token_count} record(s))"
}

install_docker() {
    step "Installing Docker on VM"
    gcloud compute ssh "${VM_NAME}" --zone="${GCP_ZONE}" --quiet --command="
        set -e
        if command -v docker &>/dev/null; then
            echo 'Docker already installed -- skipping'
        else
            echo 'Installing Docker via get.docker.com...'
            curl -fsSL https://get.docker.com | sh
            sudo usermod -aG docker \"\$USER\"
            echo 'Docker installed'
        fi
    "
    ok "Docker is ready"
}

upload_project() {
    step "Packaging and uploading project files"

    local archive="/tmp/servicepulse-deploy.tar.gz"

    # Exclude git history, build output, IDE files, and local notes from the archive
    tar \
        --exclude='.git' \
        --exclude='target' \
        --exclude='.idea' \
        --exclude='notes' \
        -czf "${archive}" \
        -C "$(dirname "${PROJECT_ROOT}")" \
        "${PROJECT_FOLDER}"

    # Empty remote path defaults to home directory -- pscp.exe does not expand ~/
    gcloud compute scp "${archive}" "${VM_NAME}:" --zone="${GCP_ZONE}" --quiet

    gcloud compute ssh "${VM_NAME}" --zone="${GCP_ZONE}" --quiet --command="
        set -e
        # sudo required because caddy/data and caddy/config are owned by root after docker compose ran
        sudo rm -rf ${REMOTE_APP_DIR}
        tar -xzf ~/servicepulse-deploy.tar.gz -C ~/
        rm ~/servicepulse-deploy.tar.gz
        echo 'Project ready at ${REMOTE_APP_DIR}'
    "

    # Write .env directly on the VM to avoid CRLF or missing-file issues on Windows
    gcloud compute ssh "${VM_NAME}" --zone="${GCP_ZONE}" --quiet --command="
        cat > ${REMOTE_APP_DIR}/.env << 'EOF'
SPRING_DATASOURCE_URL=jdbc:postgresql://pr_servicepulse_db:5432/servicepulse
SPRING_DATASOURCE_USERNAME=servicepulse
SPRING_DATASOURCE_PASSWORD=servicepulse_password
POSTGRES_DB=servicepulse
POSTGRES_USER=servicepulse
POSTGRES_PASSWORD=servicepulse_password
EOF
    "

    rm -f "${archive}"
    ok "Project uploaded"
}

deploy_stack() {
    step "Starting Docker Compose stack"
    gcloud compute ssh "${VM_NAME}" --zone="${GCP_ZONE}" --quiet --command="
        set -e
        cd ${REMOTE_APP_DIR}
        # Bring down first to ensure Caddy reloads the new Caddyfile and clears stale ACME state
        sudo docker compose down --remove-orphans || true
        sudo docker compose up --build -d
    "
    ok "Stack is running"
}

wait_for_cert() {
    step "Waiting for Caddy to obtain or load TLS certificate (max 5 minutes)"

    local attempts=60
    while [[ ${attempts} -gt 0 ]]; do
        local caddy_log
        caddy_log=$(gcloud compute ssh "${VM_NAME}" --zone="${GCP_ZONE}" --quiet \
            --command="sudo docker logs pr_caddy 2>&1 | tail -40" 2>/dev/null || true)

        # Match either: fresh certificate issuance OR loading pre-existing certs from storage.
        # "serving initial configuration" appears in both cases once Caddy is ready.
        if echo "${caddy_log}" | grep -qi \
            "certificate obtained\|serving certificate\|serving initial configuration"; then
            ok "Caddy is serving with TLS certificate"
            return 0
        fi

        # Surface DNS errors early so the user can act
        if echo "${caddy_log}" | grep -qi "acme.*error\|challenge.*failed\|no such host"; then
            warn "Caddy reported an error -- verify both DNS records point to the VM IP, not 127.0.0.1"
            echo "${caddy_log}" | grep -i "error\|failed\|no such host" | tail -5
        fi

        attempts=$((attempts - 1))
        echo "  Waiting... (${attempts} retries left)"
        sleep 5
    done

    warn "Certificate not confirmed within 5 minutes."
    warn "Run 'sudo docker logs pr_caddy' on the VM to investigate."
    warn "Both DNS records must point to the VM external IP, not 127.0.0.1."
}

fetch_cert_data() {
    step "Downloading Caddy certificate data to ./caddy/"

    # Resolve remote home -- pscp.exe does not expand ~/
    local remote_home
    remote_home=$(gcloud compute ssh "${VM_NAME}" --zone="${GCP_ZONE}" --quiet \
        --command="echo \$HOME")

    # caddy/data is written by the Docker daemon (root), so pscp cannot read it directly.
    # Copy to a temp directory and fix ownership before downloading.
    gcloud compute ssh "${VM_NAME}" --zone="${GCP_ZONE}" --quiet --command="
        set -e
        sudo cp -r ${remote_home}/${PROJECT_FOLDER}/caddy/data/caddy /tmp/caddy-cert-export
        sudo chown -R \$USER:\$(id -gn) /tmp/caddy-cert-export
    "

    mkdir -p "${PROJECT_ROOT}/caddy/data"
    gcloud compute scp --recurse \
        "${VM_NAME}:/tmp/caddy-cert-export" \
        "${PROJECT_ROOT}/caddy/data/" \
        --zone="${GCP_ZONE}" --quiet

    # Rename downloaded folder to match expected path caddy/data/caddy
    mv "${PROJECT_ROOT}/caddy/data/caddy-cert-export" "${PROJECT_ROOT}/caddy/data/caddy" 2>/dev/null || true

    # Remove temp copy from VM
    gcloud compute ssh "${VM_NAME}" --zone="${GCP_ZONE}" --quiet \
        --command="rm -rf /tmp/caddy-cert-export"

    ok "Certificate data saved to ./caddy/data/caddy/"
    echo
    warn "Commit the cert data:"
    echo "  git add -f caddy/data"
    echo "  git commit -m 'chore: add TLS certificate data for local evaluation'"
}

print_summary() {
    local external_ip
    external_ip=$(gcloud compute instances describe "${VM_NAME}" \
        --zone="${GCP_ZONE}" \
        --format="get(networkInterfaces[0].accessConfigs[0].natIP)" \
        --quiet)

    echo
    echo "-------------------------------------------------------"
    echo " Deployment complete"
    echo "-------------------------------------------------------"
    echo " VM external IP : ${external_ip}"
    echo " App            : https://pawel-ryfiak-infra3.mooo.com"
    echo " Adminer        : https://adminer.pawel-ryfiak-infra3.mooo.com"
    echo "-------------------------------------------------------"
    echo
    echo " Next steps:"
    echo "  1. Verify the app is reachable at the URLs above."
    echo "  2. Commit ./caddy/data/ (see instructions above)."
    echo "  3. Run ./infra/destroy.sh when the VM is no longer needed."
    echo "     The destroy script points FreeDNS back to 127.0.0.1."
}

# ---- Main --------------------------------------------------------------------

main() {
    echo
    echo "-------------------------------------------------------"
    echo " ServicePulse -- GCP Deployment Script"
    echo "-------------------------------------------------------"
    echo

    check_prerequisites
    configure_project
    create_firewall_rule
    create_vm
    update_freedns "$(get_vm_external_ip)"
    install_docker
    upload_project
    deploy_stack
    wait_for_cert
    fetch_cert_data
    print_summary
}

main "$@"
