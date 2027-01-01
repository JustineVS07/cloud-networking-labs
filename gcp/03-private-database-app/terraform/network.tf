resource "google_compute_network" "vpc" {
  name                    = "vpc-libro"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "app" {
  name                     = "subnet-libro"
  region                   = "us-east1"
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = "10.31.1.0/24"
  private_ip_google_access = true
}

resource "google_compute_global_address" "rango_sql" {
  name          = "rango-sql"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  address       = "10.40.0.0"
  prefix_length = 20
  network       = google_compute_network.vpc.id
}

resource "google_service_networking_connection" "peering" {
  network                 = google_compute_network.vpc.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.rango_sql.name]
}
