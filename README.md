# Cloud and networking labs

**English** | [Español](es/README.md)

Cloud and networking architectures I build, test and document.

## Google Cloud

| # | Lab | Topics |
|---|---|---|
| 01 | [Private, highly available website](gcp/01-highly-available-web/) | VPC, Cloud NAT, firewall, IAP, IAM, Cloud Storage, MIG, load balancer |
| 02 | [Multicloud network with AWS over HA VPN](gcp/02-multicloud-vpn-aws/) | HA VPN, Cloud Router, BGP, IPsec, AWS Site-to-Site VPN, failover |
| 03 | [Public app with a private database](gcp/03-private-database-app/) | Cloud Run, Cloud SQL, private services access, Secret Manager, IAM, Artifact Registry, Terraform, canary |
| 04 | [Private access: PGA, PSA and PSC compared](gcp/04-private-access/) | Private Google Access, private services access, Private Service Connect, Cloud DNS, internal load balancer, overlapping ranges, Terraform |

## AWS

See [lab 02](gcp/02-multicloud-vpn-aws/), which connects AWS and Google Cloud.

## Networking

Coming soon.

## How it is organized

- `gcp/`, `aws/` and `networking/`: one numbered folder per lab
- `template/`: the format I use to document each one
- [`es/`](es/): everything in Spanish

Commands use variables instead of real values. These resources can generate costs: every lab includes its cleanup.
