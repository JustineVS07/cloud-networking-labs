resource "google_compute_network" "cliente" {
  name                    = "vpc-cliente"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "cliente" {
  name                     = "subnet-cliente"
  region                   = "us-east1"
  network                  = google_compute_network.cliente.id
  ip_cidr_range            = "10.50.0.0/24"
  private_ip_google_access = true
}

resource "google_compute_firewall" "iap" {
  name          = "cliente-permitir-iap"
  network       = google_compute_network.cliente.id
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["ssh-iap"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}
