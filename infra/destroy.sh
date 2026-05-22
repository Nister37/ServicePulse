#!/usr/bin/env bash
# infra/destroy.sh — Delete the GCP VM created by deploy.sh.
#
# What this script does:
#   1. Deletes the VM and its boot disk.
#   2. Points the FreeDNS record back to 127.0.0.1.
#   3. Optionally deletes the firewall rule with --with-firewall.
#
# Local ./caddy/data/ certificates are NOT touched.
#
# Usage:
#   ./infra/destroy.sh                  -- delete VM only
#   ./infra/destroy.sh --with-firewall  -- delete VM and firewall rule
#
# GCP_PROJECT_ID is read from .env at the project root (or exported beforehand).

set -euo pipefail

# ---- Resolve project root and load .env --------------------------------------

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

GCP_PROJECT_ID="${GCP_PROJECT_ID:?Error: GCP_PROJECT_ID is required.}"
GCP_ZONE="${GCP_ZONE:-europe-west1-b}"
VM_NAME="${VM_NAME:-pr-servicepulse-vm}"
FIREWALL_RULE="pr-allow-http-https"
FREEDNS_UPDATE_URL="https://freedns.afraid.org/dynamic/update.php"
FREEDNS_UPDATE_TOKENS="${FREEDNS_UPDATE_TOKENS:-T3JjcE1Vc09oaEFqb2FLdGtIZ3hEelkwOjI2MDA0OTYy}"
FREEDNS_LOCAL_IP="${FREEDNS_LOCAL_IP:-127.0.0.1}"

# ---- Output helpers ----------------------------------------------------------

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

step() { echo -e "\n${CYAN}[STEP] $*${NC}"; }
ok()   { echo -e "${GREEN}[OK]   $*${NC}"; }
warn() { echo -e "${YELLOW}[WARN] $*${NC}"; }
die()  { echo -e "${RED}[ERR]  $*${NC}" >&2; exit 1; }

# ---- Step functions ----------------------------------------------------------

check_prerequisites() {
    step "Checking prerequisites"
    command -v gcloud &>/dev/null \
        || die "gcloud CLI not found. Install: https://cloud.google.com/sdk/docs/install"
    command -v curl &>/dev/null \
        || die "curl not found. Install curl or run this script from Git Bash/WSL."
    gcloud auth print-access-token &>/dev/null \
        || die "Not authenticated. Run: gcloud auth login"
    ok "gcloud and curl are available"
}

update_freedns() {
    local target_ip="${1:?target IP is required}"
    local normalized_tokens="${FREEDNS_UPDATE_TOKENS//,/ }"
    local token_count=0

    step "Updating FreeDNS record to ${target_ip}"

    for token in ${normalized_tokens}; do
        local response
        token_count=$((token_count + 1))

        if ! response=$(curl -fsS --max-time 30 "${FREEDNS_UPDATE_URL}?${token}&address=${target_ip}" 2>&1); then
            die "FreeDNS update failed: ${response}"
        fi

        [[ -z "${response}" ]] || echo "  ${response}"
    done

    [[ ${token_count} -gt 0 ]] || die "No FreeDNS update tokens configured"

    # Two subdomains are registered (app + adminer), so two tokens are required.
    # A single token means one record will not be updated and the other subdomain
    # will remain pointing at the wrong IP.
    if [[ ${token_count} -lt 2 ]]; then
        warn "Only ${token_count} FreeDNS token(s) found — expected 2 (one per subdomain)."
        warn "Set FREEDNS_UPDATE_TOKENS=app-token,adminer-token in .env to update both records."
    fi

    ok "FreeDNS updated (${token_count} record(s))"
}

# ---- Parse arguments ---------------------------------------------------------

WITH_FIREWALL=false
for arg in "$@"; do
    [[ "${arg}" == "--with-firewall" ]] && WITH_FIREWALL=true
done

# ---- Main --------------------------------------------------------------------

check_prerequisites

gcloud config set project "${GCP_PROJECT_ID}" --quiet

step "Deleting VM '${VM_NAME}'"
if gcloud compute instances describe "${VM_NAME}" --zone="${GCP_ZONE}" --quiet &>/dev/null; then
    gcloud compute instances delete "${VM_NAME}" \
        --zone="${GCP_ZONE}" \
        --quiet
    ok "VM '${VM_NAME}' deleted"
else
    warn "VM '${VM_NAME}' not found -- nothing to delete"
fi

update_freedns "${FREEDNS_LOCAL_IP}"

if [[ "${WITH_FIREWALL}" == true ]]; then
    step "Deleting firewall rule '${FIREWALL_RULE}'"
    if gcloud compute firewall-rules describe "${FIREWALL_RULE}" --quiet &>/dev/null; then
        gcloud compute firewall-rules delete "${FIREWALL_RULE}" --quiet
        ok "Firewall rule '${FIREWALL_RULE}' deleted"
    else
        warn "Firewall rule '${FIREWALL_RULE}' not found -- nothing to delete"
    fi
fi

echo
ok "Destroy complete. GCP resources removed."
warn "Local ./caddy/data/ certificates have NOT been deleted."

