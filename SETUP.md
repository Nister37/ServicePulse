# Setup Guide

This guide covers every step required to go from a fresh clone to a fully operational deployment — both on GCP (with a valid TLS certificate) and locally.

For architecture and configuration reference, see [doc/infrastructure.md](doc/infrastructure.md).

---

## Prerequisites

| Tool | Minimum version | Purpose |
|---|---|---|
| Docker | 24+ | Container runtime |
| Docker Compose | v2 | Stack orchestration |
| gcloud CLI | latest | GCP provisioning and SSH |
| Bash | 4+ | Running the shell scripts (native on Linux/macOS; Git Bash or WSL on Windows) |
| A GCP project | — | Compute Engine VM |
| A FreeDNS account | — | Free `mooo.com` subdomains |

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

The `.env` file is already populated with working defaults for local use. Edit it only if you need different database credentials. See [doc/infrastructure.md](doc/infrastructure.md#environment-variables) for a description of every variable.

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
   - **Destination:** `127.0.0.1` (update to GCP IP before deploying)
4. Create the second record with identical settings:
   - **Subdomain:** `adminer.pawel-ryfiak-infra3`
   - **Domain:** `mooo.com`
   - **Destination:** `127.0.0.1`

Verify the records propagated:

```bash
nslookup pawel-ryfiak-infra3.mooo.com
nslookup adminer.pawel-ryfiak-infra3.mooo.com
```

Both must resolve to the expected IP before proceeding.

---

## 3. Run Locally (no TLS)

Local runs serve over plain HTTP on port 80. The pre-downloaded TLS certificate in `./caddy/data/` allows Caddy to serve HTTPS locally once the DNS records point to `127.0.0.1`.

```bash
docker compose up --build
```

| URL | Description |
|---|---|
| `http://localhost/` | Dashboard (HTTP only, no cert yet) |
| `http://adminer.localhost/` | Adminer |
| `localhost:5433` | PostgreSQL direct access |

Once you have the certificate (step 5), switch DNS back to `127.0.0.1` and the HTTPS URLs will resolve locally.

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

### 4.2 Update FreeDNS records to the GCP IP

The deploy script will create the VM and print its external IP partway through.
If you do not know the IP yet:

1. Run the deploy script — it will halt at "Waiting for cert" if DNS is wrong.
2. Look up the IP it printed or run:
   ```bash
   gcloud compute instances describe pr-servicepulse-vm \
     --zone=europe-west1-b \
     --format="get(networkInterfaces[0].accessConfigs[0].natIP)"
   ```
3. Update both FreeDNS A records to that IP and verify with `nslookup`.

### 4.3 Run the deploy script

**Windows** (Git Bash or WSL):

```bash
export GCP_PROJECT_ID=your-gcp-project-id
chmod +x infra/deploy.sh infra/destroy.sh
./infra/deploy.sh
```

**Linux / macOS:**

```bash
export GCP_PROJECT_ID=your-gcp-project-id
chmod +x infra/deploy.sh infra/destroy.sh
./infra/deploy.sh
```

The script is fully idempotent — re-running it skips already-completed steps. What it does:

1. Creates GCP firewall rule `pr-allow-http-https` (ports 80, 443)
2. Creates VM `pr-servicepulse-vm` (e2-micro, Ubuntu 24.04 LTS)
3. Installs Docker on the VM
4. Archives and uploads the project
5. Writes `.env` credentials on the VM
6. Runs `docker compose up --build -d`
7. Waits for Caddy to confirm TLS certificate issuance (max 2 minutes)
8. Downloads `./caddy/data/` to your local machine

Optional overrides:

```bash
export GCP_ZONE=us-central1-a       # default: europe-west1-b (Belgium)
export VM_NAME=my-custom-vm         # default: pr-servicepulse-vm
```

### 4.4 Verify the live deployment

Open a browser and confirm both URLs are reachable over HTTPS:

- `https://pawel-ryfiak-infra3.mooo.com`
- `https://adminer.pawel-ryfiak-infra3.mooo.com`

---

## 5. Switch to Local Evaluation

After the GCP deployment succeeds and the certificates have been downloaded:

1. Update both FreeDNS A records back to `127.0.0.1`.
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
export GCP_PROJECT_ID=your-gcp-project-id
./infra/destroy.sh                  # deletes the VM only
./infra/destroy.sh --with-firewall  # deletes the VM and the firewall rule
```

Local files and certificates are not touched.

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

| Symptom | Likely cause | Fix |
|---|---|---|
| `ERR_NAME_NOT_RESOLVED` in browser | DNS record not updated or not propagated | Run `nslookup` to verify; update FreeDNS record and wait |
| `ERR_SSL_PROTOCOL_ERROR` | Connecting to raw IP instead of domain | Use the domain URL, not the IP |
| `certificate obtained` never appears in Caddy logs | Port 80 not reachable from internet | Verify GCP firewall rule `pr-allow-http-https` exists and both DNS records point to the VM IP |
| `KATASTROFALNY: autoryzacja hasłem nie powiodła się` | Local PostgreSQL on port 5432 intercepting connections | Docker maps PostgreSQL to `5433`; ensure `SPRING_DATASOURCE_URL` uses port `5433` |
| `Permission denied` on `caddy/data` | Docker writes files as root | The deploy script handles this; re-run `./infra/deploy.sh` |
| Stack fails to start locally after cert download | `caddy/data/caddy` folder missing or empty | Re-run `./infra/deploy.sh` — it will skip all steps and retrigger the cert download |







