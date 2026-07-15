# variables.tf
# Inputs for this project. Real values go in terraform.tfvars (which you
# should add to .gitignore so you don't commit project-specific values).

variable "project_id" {
  description = "Your GCP project ID (the AWS-account-equivalent boundary)."
  type        = string
}

variable "region" {
  description = "Default region for resources."
  type        = string
  default     = "us-central1"
}
