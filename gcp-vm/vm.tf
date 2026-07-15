# vm.tf
# The VM itself. No external IP, Shielded VM on, OS Login on, running as the
# least-privilege service account, reachable only via IAP SSH.

resource "google_compute_instance" "vm" {
  name         = "hermes-vm"
  machine_type = var.machine_type
  zone         = var.zone

  tags = ["iap-ssh"] # matches the firewall rule's target_tags

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 20            # GB
      type  = "pd-balanced" # good price/performance default
    }
  }

  # Attach the persistent data disk. Setting device_name fixes the in-VM
  # path to /dev/disk/by-id/google-hermes-data, stable across reboots.
  attached_disk {
    source      = google_compute_disk.hermes_data.id
    device_name = "hermes-data"
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id
    # NOTE: no `access_config` block on purpose.
    # That absence is what makes this VM have NO external IP.
    # Outbound traffic leaves through Cloud NAT instead.
  }

  # Shielded VM: verified boot chain, protects against boot-/kernel-level tampering.
  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  # Run as our dedicated SA. cloud-platform scope + minimal IAM roles is the
  # modern pattern: scopes open the door, IAM decides what's actually allowed.
  service_account {
    email  = google_service_account.vm.email
    scopes = ["cloud-platform"]
  }

  # OS Login: your SSH access is managed through IAM, not pasted-in metadata keys.
  # Both keys live in ONE metadata block. The startup script is read from the
  # file next to this .tf. REMOVE the old `metadata_startup_script` argument —
  # it conflicts with the "startup-script" key below.
  metadata = {
    enable-oslogin = "TRUE"
    startup-script = file("${path.module}/startup.sh")
  }

  depends_on = [
    google_compute_router_nat.nat, # ensure egress exists before boot/apt
    google_project_service.compute,
  ]
}
