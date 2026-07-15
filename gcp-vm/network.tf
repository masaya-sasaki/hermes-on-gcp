# network.tf
# A custom VPC (NOT the default network, which ships with permissive firewall
# rules). Custom networks have only the implied rules: deny all ingress,
# allow all egress. So nothing can reach the VM unless we explicitly allow it.

resource "google_compute_network" "vpc" {
  name                    = "hermes-vpc"
  auto_create_subnetworks = false # custom mode: we define the one subnet we want
  depends_on              = [google_project_service.compute]
}

resource "google_compute_subnetwork" "subnet" {
  name          = "hermes-subnet"
  ip_cidr_range = "10.10.0.0/24"
  region        = var.region
  network       = google_compute_network.vpc.id

  # Lets the VM reach Google APIs over internal routing even with no external IP.
  private_ip_google_access = true
}

# --- Egress: Cloud NAT (the "NAT Gateway" equivalent) ---
# The VM has no external IP. This is how it makes OUTBOUND connections
# (apt, Docker pulls, LLM API calls) without being reachable from outside.

resource "google_compute_router" "router" {
  name    = "hermes-router"
  region  = var.region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "nat" {
  name                               = "hermes-nat"
  router                             = google_compute_router.router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

# --- Ingress: SSH allowed ONLY from Google's IAP range ---
# 35.235.240.0/20 is the fixed range IAP TCP forwarding connects from.
# Your laptop can't hit port 22 directly; it must tunnel through IAP,
# which authenticates you via IAM first.

resource "google_compute_firewall" "allow_iap_ssh" {
  name      = "allow-iap-ssh"
  network   = google_compute_network.vpc.id
  direction = "INGRESS"

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["35.235.240.0/20"] # IAP TCP forwarding range only
  target_tags   = ["iap-ssh"]         # applies only to VMs tagged "iap-ssh"
}
