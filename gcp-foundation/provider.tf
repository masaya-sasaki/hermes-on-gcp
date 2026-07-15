# provider.tf
# Pins Terraform + the Google provider, configures the provider, and
# enables the one API this project needs (as code, not a console click).

terraform {
  required_version = ">= 1.9"

  required_providers {
    google = {
      source = "hashicorp/google"
      # 7.x is the current major (7.36.0 as of mid-2026). Pinning the major
      # lets you get bug fixes via `terraform init -upgrade` without an
      # unexpected breaking change landing on you.
      version = "~> 7.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region

  # NOTE: there is intentionally no `credentials` argument here.
  # Terraform automatically uses your Application Default Credentials
  # (set via `gcloud auth application-default login`), which are
  # short-lived. Never point this at a downloaded service-account JSON
  # key file — that's the most common way GCP credentials leak.
}

# Enable the Cloud Storage API as a managed resource.
resource "google_project_service" "storage" {
  service = "storage.googleapis.com"

  # Don't disable the API when you run `terraform destroy`. Disabling an
  # API can knock out everything depending on it, so we only manage that
  # it's *on*, never that it gets turned off.
  disable_on_destroy = false
}
