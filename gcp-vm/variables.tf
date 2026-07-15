# variables.tf

variable "project_id" {
  description = "Your GCP project ID."
  type        = string
}

variable "region" {
  description = "Region for the network, NAT, and VM."
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "Zone for the VM (must be inside the region above)."
  type        = string
  default     = "us-central1-a"
}

variable "machine_type" {
  description = "VM size. e2-small is plenty for the Hermes gateway."
  type        = string
  default     = "e2-small"
}

variable "iap_user" {
  description = <<-EOT
    The identity allowed to SSH in via IAP, in IAM member format.
    For your own Google account this is "user:you@example.com".
  EOT
  type        = string
}

variable "model_api_key_secret_id" {
  description = "Name of the Secret Manager secret holding the model provider API key."
  type        = string
  default     = "hermes-model-api-key"
}

variable "data_disk_size_gb" {
  description = "Size of the persistent Hermes data disk, in GB."
  type        = number
  default     = 10
}

