# Prácticas de cloud y redes

[English](../README.md) | **Español**

Arquitecturas de cloud y redes que construyo, pruebo y documento.

## Google Cloud

| # | Práctica | Temas |
|---|---|---|
| 01 | [Web privada con alta disponibilidad](gcp/01-web-alta-disponibilidad/) | VPC, Cloud NAT, firewall, IAP, IAM, Cloud Storage, MIG, load balancer |
| 02 | [Red multicloud con AWS por HA VPN](gcp/02-vpn-multicloud-aws/) | HA VPN, Cloud Router, BGP, IPsec, AWS Site-to-Site VPN, failover |
| 03 | [App pública con base de datos privada](gcp/03-app-base-de-datos-privada/) | Cloud Run, Cloud SQL, private services access, Secret Manager, IAM, Artifact Registry, Terraform, canary |
| 04 | [Acceso privado: PGA, PSA y PSC comparados](gcp/04-acceso-privado/) | Private Google Access, private services access, Private Service Connect, Cloud DNS, load balancer interno, rangos solapados, Terraform |

## AWS

Ver la [práctica 02](gcp/02-vpn-multicloud-aws/), que conecta AWS y Google Cloud.

## Networking

Próximamente.

## Cómo está organizado

- `gcp/`, `aws/` y `networking/`: una carpeta numerada por práctica
- `plantilla/`: el formato que uso para documentar cada una
- Los scripts y las capturas están una sola vez, en la carpeta en inglés de cada práctica

Los comandos usan variables en lugar de valores reales. Crear estos recursos puede generar costos: cada práctica incluye su limpieza.
