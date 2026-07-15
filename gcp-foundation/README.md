# gcp-foundation (Stack 1)

The **bootstrap layer** for this GCP setup. It contains the things that must exist
_before_ anything else can run, provisioned with Terraform.

> See **Stack 2 — [`gcp-vm`](../gcp-vm/README.md)** for the live system this bootstraps —
> the hardened VM running the Hermes agent. That stack depends on this one and won't
> `terraform init` successfully until this stack has been applied.

It does two jobs:

1. **Owns the Terraform state bucket** (`PROJECT_ID-tfstate`) — versioning on, uniform
   bucket-level access on, public access prevention **enforced**. All other stacks
   (including `gcp-vm`) store their state here, under a different `prefix` each.
2. **Enables the one GCP API this stack itself needs** (`storage.googleapis.com`) as code
   (`google_project_service`), so it's reproducible instead of a console click.
   `gcp-vm` enables its own separate set of APIs (`compute`, `iap`, `oslogin`, `iam`,
   `secretmanager`) independently — each stack owns only what it uses.

Auth is via **Application Default Credentials** — no service-account key files anywhere.

> This stack holds **no secrets** (no API keys live here — those belong to `gcp-vm` and
> Secret Manager). The only sensitive artifact is Terraform state, which is kept out of
> git. See [Secrets & git hygiene](#secrets--git-hygiene) below.

---

## Bootstrap (first time / after a rebuild)

There's a chicken-and-egg problem: the state bucket can't store the state of its own
creation, so it's created once **by hand** before `terraform init` can use it as a backend.

```bash
# 1. Authenticate
gcloud auth application-default login

# 2. Create the hardened state bucket (one-time, by hand)
gcloud storage buckets create gs://PROJECT_ID-tfstate \
  --project=PROJECT_ID \
  --location=us-central1 \
  --uniform-bucket-level-access \
  --public-access-prevention=enforced
gcloud storage buckets update gs://PROJECT_ID-tfstate --versioning

# 3. Now Terraform can use it as a backend
cp backend.tf.example backend.tf
# edit backend.tf: replace the placeholder bucket name with PROJECT_ID-tfstate above
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars: fill in project_id, region

terraform init
terraform plan
terraform apply
```

After that, normal usage is just:

```bash
cd ~/gcp-foundation
terraform plan
terraform apply
```

**Once this stack is applied, move on to [Stack 2 — `gcp-vm`](../gcp-vm/README.md)** —
its Setup section picks up from here.

---

## Secrets & git hygiene

Never committed: `*.tfstate*`, `.terraform/`, `*.tfvars`, `backend.tf` (real values), and
any stray credential JSON. **Do** commit `backend.tf.example`, `terraform.tfvars.example`,
and `.terraform.lock.hcl` (it pins provider versions for reproducible rebuilds).

Verify before pushing with [GitLeaks](https://github.com/gitleaks/gitleaks):

```bash
gitleaks dir . -v     # scan files on disk
gitleaks git . -v     # scan committed history
```

---

## Where this fits

This is the foundation that **`gcp-vm`** (Stack 2) builds on top of. That stack is the
live system — the hardened VM running the Hermes agent, Cloud NAT, firewall, dedicated
service account, persistent data disk, and Secret Manager.

➡️ **Full details, runbook, start/stop/resume, and costs are in the
[gcp-vm README](../gcp-vm/README.md).**
