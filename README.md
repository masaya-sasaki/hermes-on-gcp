# hermes-on-gcp

A self-hosted [Hermes Agent](https://github.com/NousResearch/hermes-agent) running on a
hardened, least-privilege GCP VM — provisioned entirely with Terraform, with its memory
on a persistent disk that survives every rebuild.

No public IP. SSH only through IAP. Multi-model via OpenRouter. Built as a safe, isolated
space to experiment with agent infrastructure without running anything on bare metal.

## Structure

Two independent Terraform stacks, applied in order:

| Stack | What it does | |
|---|---|---|
| [`gcp-foundation/`](gcp-foundation/README.md) | Bootstraps the hardened state bucket + enables its own API | run first |
| [`gcp-vm/`](gcp-vm/README.md) | The live system: VPC, Cloud NAT, firewall, service account, VM, persistent disk, Hermes in Docker | run second |

Start with `gcp-foundation/README.md` — it walks through the one-time bootstrap, then
hands off to `gcp-vm/README.md` for everything else: setup, SSH, day-to-day operation,
and cost.

## Security posture

Least-privilege throughout: dedicated service account with only the roles it needs, no
service-account key files, secrets never touch Terraform state, state bucket is versioned
and public-access-prevented. Built through iterative, AI-assisted infra work rather than
a from-scratch professional audit — see each stack's README for specifics.

## Status

Personal infrastructure project, not a template for production use. In steady state —
VM stopped and Cloud NAT torn down between sessions — this runs about $3/month (mostly
the persistent disk). Fully active with the VM and NAT both up continuously, it's closer
to $46/month. See `gcp-vm/README.md` for the full breakdown and the pause/resume commands.
