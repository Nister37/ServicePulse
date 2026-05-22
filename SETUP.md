# Setup Guide

This guide covers every step required to go from a fresh clone to a fully operational deployment — both on GCP (with a valid TLS certificate) and locally.

For architecture and configuration reference, see [doc/infrastructure.md](doc/infrastructure.md).

(Note: no need to go through FreeDNS steps if you don't want to make changes. This setup guide serves also as history of my work)

---

## Prerequisites

**For local deployment** (Step 3 only):

| Tool | Minimum version | Purpose |
|---|---|---|
| Docker | 24+ | Container runtime |
| Docker Compose | v2 | Stack orchestration |

**Additionally required for GCP deployment** (Steps 4–6):

| Tool / Account | Minimum version | Purpose |
|---|---|---|
| gcloud CLI | latest | GCP provisioning and SSH |
| Bash | 4+ | Running the shell scripts (native on Linux/macOS; Git Bash or WSL on Windows) |
| A GCP project | — | Compute Engine VM |
| A FreeDNS account | — | Free `mooo.com` subdomains (only needed if re-registering from scratch) |

**Install gcloud CLI:**

- **Linux:** `curl https://sdk.cloud.google.com | bash && exec -l $SHELL`
- **macOS:** `brew install --cask google-cloud-sdk`
- **Windows:** Download the installer from [cloud.google.com/sdk/docs/install](https://cloud.google.com/sdk/docs/install), then use Git Bash or WSL for the scripts.

---

## 1. Clone and Configure

```bash
git clone <repo-url>
cd pawel-ryfiak
```

Copy the example environment file and fill in your credentials:

```bash
cp .env.example .env
```

---

## 2. Register FreeDNS Subdomains

Two A records are required. The domain `mooo.com` is a free shared domain available at [freedns.afraid.org](https://freedns.afraid.org).

![FreeDNS subdomain setup](doc/freedns.gif)

1. Create a free account at [freedns.afraid.org](https://freedns.afraid.org).
2. Navigate to **Subdomains** and click **Add**.
3. Create the first record:
   - **Type:** `A`
   - **Subdomain:** `pawel-ryfiak-infra3`
   - **Domain:** `mooo.com`
   - **Destination:** `127.0.0.1` (the deploy script updates this to the GCP IP)
4. Create the second record with identical settings:
   - **Subdomain:** `adminer.pawel-ryfiak-infra3`
   - **Domain:** `mooo.com`
   - **Destination:** `127.0.0.1`

Verify the records propagated:

```bash
nslookup pawel-ryfiak-infra3.mooo.com
nslookup adminer.pawel-ryfiak-infra3.mooo.com
```

Both should resolve to `127.0.0.1` before local evaluation. The deploy script points the record at the VM during deployment.

---

## 3. Run Locally

TLS certificates are committed to the repository in `./caddy/data/`. Caddy loads them on startup, so HTTPS works immediately — but only when the domain resolves to `127.0.0.1` so the browser routes the request to your local machine.

**How TLS works here (short version):**
- Caddy contacts Let's Encrypt once (during `deploy.sh`) and proves domain ownership over plain HTTP on port 80 — this is the ACME HTTP-01 challenge.
- Let's Encrypt issues a signed certificate and Caddy stores the certificate files in `./caddy/data/`.
- Because the certificate is domain-bound (not IP-bound), the same files are valid from any machine, including `localhost`.
- When FreeDNS points the domain back to `127.0.0.1`, your browser resolves the domain to your own machine, Caddy presents the certificate, and the connection is fully encrypted.

Make sure the FreeDNS A records for both subdomains resolve to `127.0.0.1`:

```bash
nslookup pawel-ryfiak-infra3.mooo.com
# expected: 127.0.0.1
```

If they already resolve to `127.0.0.1` (the normal resting state — what `destroy.sh` resets to, and the default if you have not yet deployed to GCP), start the stack:

```bash
docker compose up --build
```

| URL | Description |
|---|---|
| `https://pawel-ryfiak-infra3.mooo.com` | Dashboard (HTTPS, valid Let's Encrypt cert) |
| `https://adminer.pawel-ryfiak-infra3.mooo.com` | Adminer (HTTPS) |
| `localhost:5433` | PostgreSQL direct access |

> **If the domain does not resolve to 127.0.0.1 yet** (e.g., DNS still points to the GCP VM), run `infra/destroy.sh` first. It updates FreeDNS automatically and leaves the certificate files untouched.

---

## 4. Deploy to GCP

### 4.1 Authenticate with gcloud

**Linux / macOS:**

```bash
gcloud auth login
gcloud config set project YOUR_GCP_PROJECT_ID
```

**Windows (Git Bash or WSL):**

```bash
gcloud auth login
gcloud config set project YOUR_GCP_PROJECT_ID
```

On Windows, `gcloud auth login` opens a browser window automatically.

### 4.2 FreeDNS update tokens — two required

The deploy script reads the VM public IP and calls the FreeDNS Dynamic DNS update URL for **each** registered subdomain. There are two subdomains, so **two separate tokens** are needed — one for `pawel-ryfiak-infra3.mooo.com` and one for `adminer.pawel-ryfiak-infra3.mooo.com`. If only one token is configured, the script will update only that record and emit a warning; the other record will retain its old IP and the corresponding URL will time out.

**How to get both tokens:**

1. Log in to [freedns.afraid.org](https://freedns.afraid.org) → **Dynamic DNS** (left menu).
2. You will see one update URL per subdomain. For each URL, the token is the value between `update.php?` and `&address=` (or the end of the URL if no `&address=` is present).

![FreeDNS Dynamic DNS token location](doc/DynamicDNS.gif)

3. Add both tokens to your `.env` file as a comma-separated value:

```dotenv
FREEDNS_UPDATE_TOKENS=token-for-app-subdomain,token-for-adminer-subdomain
```

The scripts source `.env` automatically — do not export manually.

Treat these tokens like passwords: anyone holding a token can redirect that subdomain to any IP. Rotate them in FreeDNS if they are exposed or shared, then update `.env`.

### 4.3 Run the deploy script

Make sure `GCP_PROJECT_ID` is set in your `.env` file (it was added when you ran `cp .env.example .env` in Step 1). The scripts source `.env` automatically.

**Windows** (Git Bash or WSL) / Linux / macOS:

```bash
chmod +x infra/deploy.sh infra/destroy.sh
./infra/deploy.sh
```

The script is fully idempotent, so re-running it skips already-completed steps.

It provisions or reuses the VM, points FreeDNS at the VM, starts the Docker Compose stack, waits for TLS, and downloads `./caddy/data/`. For the full script behavior, see [GCP provisioning scripts](doc/infrastructure.md#gcp-provisioning-scripts).

Optional overrides:

```bash
export GCP_ZONE=us-central1-a       # default: europe-west1-b (Belgium)
export VM_NAME=my-custom-vm         # default: pr-servicepulse-vm
export FREEDNS_UPDATE_TOKENS=token  # default: configured in infra/deploy.sh
```

### 4.4 Verify the live deployment

Open a browser and confirm both URLs are reachable over HTTPS:

- `https://pawel-ryfiak-infra3.mooo.com`
- `https://adminer.pawel-ryfiak-infra3.mooo.com`

---

## 5. Switch to Local Evaluation

After the GCP deployment succeeds and the certificates have been downloaded:

1. Run `infra/destroy.sh`; it deletes the VM and points FreeDNS back to `127.0.0.1`.
2. Wait for DNS propagation (usually under a minute for FreeDNS):
   ```bash
   nslookup pawel-ryfiak-infra3.mooo.com
   # must return 127.0.0.1
   ```
3. Start the local stack:
   ```bash
   docker compose up --build
   ```
4. Caddy loads the certificate from `./caddy/data/` and serves HTTPS locally:
   - `https://pawel-ryfiak-infra3.mooo.com`
   - `https://adminer.pawel-ryfiak-infra3.mooo.com`

The certificate is valid for 90 days from issuance. No renewal is needed for evaluation purposes.

---

## 6. Tear Down GCP Resources

```bash
./infra/destroy.sh                  # deletes the VM only
./infra/destroy.sh --with-firewall  # deletes the VM and the firewall rule
```

FreeDNS is reset to `127.0.0.1`. Local files and certificates are not touched.

---

## 7. Running Tests

Tests use an in-memory H2 database and do not require Docker or a running PostgreSQL instance:

```bash
# Windows
.\mvnw.cmd test

# Linux / macOS
./mvnw test
```

Tests also run automatically inside the Docker build (stage 1 of the multi-stage `Dockerfile`).

---

## Troubleshooting

| Symptom                                            | Likely cause | Fix |
|----------------------------------------------------|---|---|
| `ERR_NAME_NOT_RESOLVED` in browser                 | DNS record not updated or not propagated | Run `nslookup` to verify; update FreeDNS record and wait |
| `ERR_SSL_PROTOCOL_ERROR`                           | Connecting to raw IP instead of domain | Use the domain URL, not the IP |
| One subdomain works, the other times out           | Only one FreeDNS token was configured; the other record was not updated | Add both tokens to `.env`: `FREEDNS_UPDATE_TOKENS=app-token,adminer-token` — see Step 4.2 |
| Site takes too long to respond / connection timeout | DNS still resolving to old GCP IP (VM deleted) | Run `ipconfig /flushdns`, then `nslookup` to confirm it returns `127.0.0.1`; if not, fix the FreeDNS record manually in the web UI and wait for propagation |
| 502 Bad Gateway — Spring Boot starts on port 8443 instead of 8080 | Stale locally-cached Docker image built before SSL was removed | Run `docker compose down --rmi local` then `docker compose up --build`; `--rmi local` removes the old image so Docker is forced to rebuild from current source |
| Site takes too long to respond (local stack running) | Caddy trying ACME because DNS points elsewhere | Make sure the FreeDNS A records resolve to `127.0.0.1` before starting (`nslookup pawel-ryfiak-infra3.mooo.com`); run `infra/destroy.sh` if they still point at the old GCP IP |
| `certificate obtained` never appears in Caddy logs | Port 80 not reachable from internet | Verify GCP firewall rule `pr-allow-http-https` exists and both DNS records point to the VM IP |
| `CRITICAL: password authentication failed`         | Local PostgreSQL on port 5432 intercepting connections | Docker maps PostgreSQL to `5433`; ensure `SPRING_DATASOURCE_URL` uses port `5433` |
| `Permission denied` on `caddy/data`                | Docker writes files as root | The deploy script handles this; re-run `./infra/deploy.sh` |
| Stack fails to start locally after cert download   | `caddy/data/caddy` folder missing or empty | Re-run `./infra/deploy.sh` — it will skip all steps and retrigger the cert download |




