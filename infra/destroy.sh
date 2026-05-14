#!/usr/bin/env bash
# infra/destroy.sh — Delete the GCP VM created by deploy.sh.
#
# What this script does:
#   1. Deletes the VM and its boot disk.
#   2. Optionally deletes the firewall rule with --with-firewall.
#
# Local ./caddy/data/ certificates are NOT touched.
#
# Usage:
#   export GCP_PROJECT_ID=your-project-id
#   ./infra/destroy.sh                  -- delete VM only
#   ./infra/destroy.sh --with-firewall  -- delete VM and firewall rule

set -euo pipefail

# ---- Configuration -----------------------------------------------------------

GCP_PROJECT_ID="${GCP_PROJECT_ID:?Error: GCP_PROJECT_ID is required.}"
GCP_ZONE="${GCP_ZONE:-europe-west1-b}"
VM_NAME="${VM_NAME:-pr-servicepulse-vm}"
FIREWALL_RULE="pr-allow-http-https"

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

# ---- Parse arguments ---------------------------------------------------------

WITH_FIREWALL=false
for arg in "$@"; do
    [[ "${arg}" == "--with-firewall" ]] && WITH_FIREWALL=true
done

# ---- Main --------------------------------------------------------------------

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

