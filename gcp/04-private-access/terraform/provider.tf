resource "google_compute_network" "proveedor" {
  name                    = "vpc-proveedor"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "proveedor" {
  name          = "subnet-proveedor"
  region        = "us-east1"
  network       = google_compute_network.proveedor.id
  ip_cidr_range = "10.50.0.0/24"
}

resource "google_compute_subnetwork" "psc_nat" {
  name          = "subnet-psc-nat"
  region        = "us-east1"
  network       = google_compute_network.proveedor.id
  ip_cidr_range = "10.70.0.0/28"
  purpose       = "PRIVATE_SERVICE_CONNECT"
}

resource "google_compute_firewall" "desde_psc" {
  name          = "proveedor-permitir-psc"
  network       = google_compute_network.proveedor.id
  source_ranges = ["10.70.0.0/28"]
  target_tags   = ["web-proveedor"]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}

resource "google_compute_firewall" "health_checks" {
  name          = "proveedor-permitir-health-checks"
  network       = google_compute_network.proveedor.id
  source_ranges = ["130.211.0.0/22", "35.191.0.0/16"]
  target_tags   = ["web-proveedor"]

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }
}
