# outputs.tf

output "vm_name" {
  value = google_compute_instance.vm.name
}

output "ssh_command" {
  description = "Run this to SSH in over IAP (no external IP needed)."
  value       = "gcloud compute ssh ${google_compute_instance.vm.name} --zone ${var.zone} --tunnel-through-iap"
}
