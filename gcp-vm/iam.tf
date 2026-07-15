# iam.tf
# A dedicated service account for the VM, plus the IAM grants that let YOU
# reach the VM over IAP. Principle throughout: grant the minimum, to a
# named identity, never reuse the broad default service account.

# --- The VM's own identity (replaces the over-privileged default SA) ---
resource "google_service_account" "vm" {
  account_id   = "hermes-vm-sa"
  display_name = "Hermes VM service account (least privilege)"
  depends_on   = [google_project_service.iam]
}

# The only roles the VM gets for now: write its own logs and metrics.
# It deliberately has NO access to anything else yet. When Hermes needs to
# read its API key from Secret Manager, you'll add a single, tightly-scoped
# secretAccessor binding on that one secret — not a broad project role.
resource "google_project_iam_member" "vm_log_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.vm.email}"
}

resource "google_project_iam_member" "vm_metric_writer" {
  project = var.project_id
  role    = "roles/monitoring.metricWriter"
  member  = "serviceAccount:${google_service_account.vm.email}"
}

# --- Your grants: allowed to open an IAP SSH tunnel, and to log in ---

# Permission to establish an IAP tunnel to resources in this project.
resource "google_project_iam_member" "iap_tunnel_user" {
  project = var.project_id
  role    = "roles/iap.tunnelResourceAccessor"
  member  = var.iap_user
}

# OS Login with admin (sudo) rights, so you can run Docker etc. on the box.
# Use roles/compute.osLogin instead if you want login WITHOUT sudo.
resource "google_project_iam_member" "os_login_user" {
  project = var.project_id
  role    = "roles/compute.osAdminLogin"
  member  = var.iap_user
}
