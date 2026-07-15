# disk.tf
# A separate persistent data disk for Hermes's state — its SQLite session DB,
# accumulated memories, and self-authored skills all live under ~/.hermes.
#
# Keeping this as its own resource, independent of the VM, is the entire point:
# the instance can be destroyed and recreated while this disk (and everything
# on it) survives. It's the EBS-volume-vs-EC2-instance split.

resource "google_compute_disk" "hermes_data" {
  name = "hermes-data"
  type = "pd-balanced"
  zone = var.zone # must match the VM's zone (zonal persistent disk)
  size = var.data_disk_size_gb

  # Guard rail: refuse to let Terraform destroy this disk. Hermes's memory
  # lives here, so a stray `terraform destroy` shouldn't be able to wipe it.
  # To intentionally delete it one day, remove this block first, then apply.
  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.compute]
}
