# Hermes-on-GCP — Runbook (Stack 2: `gcp-vm`)

A self-hosted [Hermes Agent](https://github.com/NousResearch/hermes-agent) running on a
hardened, least-privilege GCP VM, provisioned with Terraform. This file summarizes what
was built, how to start/stop it, and what to pick up later.

> **Prerequisite:** this stack reuses the state bucket and enabled APIs created by
> **Stack 1 — [`gcp-foundation`](../gcp-foundation/README.md)**. Bootstrap that stack
> first; `terraform init` here will fail against a bucket that doesn't exist yet.

**Operational note:** stop or tear down the VM when not actively using it — Cloud NAT bills continuously even while the VM itself is stopped (see [Cost](#cost-rough-while-running)).

**Security note:** this was built through iterative, AI-assisted infrastructure work rather than a from-scratch professional review. The design follows least-privilege principles throughout (see below), but treat it as a solid starting point rather than a completed audit — re-verify before relying on it for anything beyond personal experimentation.

> Replace placeholders as needed: `PROJECT_ID`, zone `us-central1-a`, region `us-central1`,
> state bucket `PROJECT_ID-tfstate`. The Docker image is `nousresearch/hermes-agent:latest`
> (Docker Hub) if you pulled it, or `hermes-agent:latest` if you built it locally.

---

## What we built

Two Terraform stacks, sharing one hardened state bucket (different `prefix` keeps their
state files independent):

**Stack 1 — `gcp-foundation/` (prefix `foundation`)** — see its own
[README](../gcp-foundation/README.md) for the bootstrap steps:

- Auth via Application Default Credentials (`gcloud auth application-default login`) — no
  service-account key files anywhere.
- A GCS state bucket, hardened: object versioning on, uniform bucket-level access on,
  public access prevention **enforced**. Created once by hand (`gcloud`) because a bucket
  can't store its own creation state.
- Enables the one API _it_ needs (`storage.googleapis.com`) as code.

**Stack 2 — `gcp-vm/` (prefix `vm`, this file)** — the live system. Enables its own APIs
(`compute`, `iap`, `oslogin`, `iam`, `secretmanager`) independently of Stack 1 — each
stack owns only what it uses:

- Custom VPC + subnet (not the permissive default network).
- **Cloud NAT** (router + NAT) for outbound internet — the VM has **no external IP**.
- Firewall allowing SSH (port 22) **only** from Google's IAP range `35.235.240.0/20`.
- A **dedicated least-privilege service account** (`hermes-vm-sa`) with only
  `logging.logWriter` + `monitoring.metricWriter`, plus a single scoped
  `secretmanager.secretAccessor` binding on one secret.
- The VM: `e2-small`, Debian 12, Shielded VM, OS Login, runs as the dedicated SA, Docker
  installed via startup script.
- A **Secret Manager secret** (`hermes-model-api-key`) — value added out-of-band, never
  through Terraform/state.
- A **separate persistent disk** (`hermes-data`, 10 GB, `prevent_destroy`) mounted at
  `/mnt/hermes-data`, holding all of Hermes's state independently of the VM.
- Hermes running in Docker, state on the persistent disk, model provider = **Gemini**
  (paid tier — does not train on prompts).

### Security properties worth remembering

- No public IP on the VM; SSH only via IAP (authenticated through IAM, no open port).
- VM runs as its own identity with minimal permissions, not the default SA.
- Secret value never touched Terraform state; the VM can _read_ one secret and nothing more.
- State bucket is versioned + public-access-prevented.

---

## Setup (first time only)

Both stacks need local, untracked config filled in from the committed examples —
these hold values specific to your project and should never be committed:

```bash
# In gcp-foundation/ and gcp-vm/:
cp backend.tf.example backend.tf
# then edit backend.tf: replace the placeholder bucket name with your real
# state bucket (e.g. "your-project-id-tfstate")

# In gcp-vm/ only:
cp terraform.tfvars.example terraform.tfvars
# then edit terraform.tfvars: fill in project_id, iap_user, etc.
```

Both `backend.tf` and `terraform.tfvars` are gitignored on purpose — see `.gitignore`.

## Setup (first time only)

Assumes Stack 1 (`gcp-foundation`) has already been bootstrapped and applied — its state
bucket must exist before this stack's `terraform init` will work.

```bash
cp backend.tf.example backend.tf
# edit backend.tf: replace the placeholder bucket name with your real state
# bucket (the same one gcp-foundation created, e.g. "your-project-id-tfstate"),
# prefix stays "vm"

cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars: fill in project_id, iap_user, etc.

terraform init
terraform plan
terraform apply
```

`backend.tf` and `terraform.tfvars` are gitignored — never commit your real values.

## Where things live

| Thing                                           | Location                                                                  |
| ----------------------------------------------- | ------------------------------------------------------------------------- |
| Foundation Terraform                            | `~/gcp-foundation/`                                                       |
| VM + Hermes Terraform                           | `~/gcp-vm/`                                                               |
| Terraform state                                 | GCS bucket `PROJECT_ID-tfstate` (prefixes `foundation`, `vm`)             |
| Hermes state (config, sessions, memory, skills) | host `/mnt/hermes-data` → container `/opt/data`                           |
| Live API key Hermes uses                        | `/mnt/hermes-data/.env` (`GOOGLE_API_KEY`), owned by container user 10000 |
| Backup copy of API key                          | Secret Manager `hermes-model-api-key` (latest version)                    |

> Note: Hermes reads its key from its own `/opt/data/.env`. Secret Manager is now a
> **backup / re-seed source**, not the live runtime source.

---

## SSH in

```bash
gcloud compute ssh hermes-vm --zone us-central1-a --tunnel-through-iap
```

## Talk to Hermes

```bash
# one-shot query
sudo docker exec -it hermes hermes chat -q "your message"

# health check
sudo docker exec -it hermes hermes doctor

# interactive TUI
sudo docker exec -it hermes hermes
```

---

## Start / Stop / Resume

### Pause (keep everything, fastest)

Stops VM compute billing; disk + all state preserved. **Cloud NAT still bills while it exists.**

```bash
gcloud compute instances stop hermes-vm --zone us-central1-a
```

### Resume from a pause

Docker + the container auto-start (`--restart unless-stopped`); the disk auto-mounts (fstab).

```bash
gcloud compute instances start hermes-vm --zone us-central1-a
# then SSH in and verify:
sudo docker ps
sudo docker exec -it hermes hermes chat -q "back online?"
```

### Cheapest pause (longer gaps) — also drop the NAT

Removes the ~$32/mo NAT charge. Rebuilds in under a minute on return.

```bash
gcloud compute instances stop hermes-vm --zone us-central1-a
cd ~/gcp-vm
terraform destroy -target=google_compute_router_nat.nat -target=google_compute_router.router
```

To come back:

```bash
cd ~/gcp-vm
terraform apply        # recreates NAT + router
gcloud compute instances start hermes-vm --zone us-central1-a
```

### Full teardown (careful)

A blanket `terraform destroy` will **fail by design** — the data disk has `prevent_destroy`,
protecting Hermes's memory. To truly delete everything you must first remove the
`lifecycle { prevent_destroy = true }` block from `disk.tf`, then destroy. Don't do this
unless you mean to lose the agent's accumulated state.

---

## Cost (rough, while running)

- `e2-small` VM: ~$13/month (stops billing when VM is stopped)
- Cloud NAT: ~$32/month (bills whenever it exists, even with VM stopped)
- Persistent disk: ~$1/month
- Gemini API: pay-per-use on your key's paid tier

Check credit usage in the console: <https://console.cloud.google.com/billing>

---

## Common operational tasks

### Restart just the container

```bash
sudo docker restart hermes
```

### Upgrade Hermes

```bash
sudo docker pull nousresearch/hermes-agent:latest
sudo docker stop hermes && sudo docker rm hermes
sudo docker run -d --name hermes --restart unless-stopped --network host \
  -e HERMES_UID=10000 -e HERMES_GID=10000 \
  -v /mnt/hermes-data:/opt/data \
  nousresearch/hermes-agent:latest gateway run
```

(State survives because it lives on the mounted disk, not in the container.)

### Change model / provider

```bash
sudo docker exec -it hermes hermes setup        # re-run wizard
# or
sudo docker exec -it hermes hermes model        # pick a model
sudo docker exec -it hermes hermes gateway restart
```

Gemini model names change often and old ones get retired (1.x and 2.0 are gone). List what
your key can use:

```bash
curl -s "https://generativelanguage.googleapis.com/v1beta/models?key=YOUR_GEMINI_KEY" | grep '"name"'
```

Use the bare name after `models/` (e.g. `gemini-2.5-flash`).

### Update the backup key in Secret Manager (run on your LAPTOP, not the VM)

The VM SA only has read access; writing a version needs your user creds.

```bash
read -rs KEY && printf '%s' "$KEY" | gcloud secrets versions add hermes-model-api-key --data-file=- ; unset KEY
gcloud secrets versions list hermes-model-api-key
```

---

## Loose ends / things to do later

1. **Telegram (or other messaging) gateway** — lets you talk to Hermes from your phone.
   It's outbound-only, so it fits the no-public-IP design with no firewall changes. See
   the Messaging Gateway docs.
2. **Launch script** — bundle the `docker run` + setup into a script on the box for clean
   restarts and upgrades.
3. **Secret hygiene** — confirmed: the redundant injected `hermes.env` was removed; Hermes
   uses only its own `/opt/data/.env`.

## Key references

- Hermes docs: <https://hermes-agent.nousresearch.com/docs>
- Hermes Docker docs: <https://hermes-agent.nousresearch.com/docs/user-guide/docker>
- Gemini API models: <https://ai.google.dev/gemini-api/docs>
- Terraform Google provider: <https://registry.terraform.io/providers/hashicorp/google/latest/docs>
