# secret.tf
# Stores the model-provider API key in Secret Manager and grants the VM's
# service account permission to read THAT ONE secret — nothing broader.
#
# IMPORTANT: this file creates the secret *container* and the *access rule*.
# It never contains the secret *value*. You add the value separately with
# gcloud (see the instructions), so the key never enters Terraform state.

resource "google_project_service" "secretmanager" {
  service            = "secretmanager.googleapis.com"
  disable_on_destroy = false
}

# The secret container. No value here on purpose.
resource "google_secret_manager_secret" "model_api_key" {
  secret_id = var.model_api_key_secret_id

  replication {
    auto {} # let Google manage replication automatically
  }

  depends_on = [google_project_service.secretmanager]
}

# The tightly-scoped grant: the VM's service account may READ this one secret.
# Note this is a binding ON THE SECRET, not a project-wide role. The SA still
# has access to nothing else. This is the least-privilege payoff from hour 2 —
# we extend its powers by exactly one secret, no more.
resource "google_secret_manager_secret_iam_member" "vm_can_read_key" {
  secret_id = google_secret_manager_secret.model_api_key.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.vm.email}"
}
