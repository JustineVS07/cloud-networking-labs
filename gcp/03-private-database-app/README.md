# Public app with a private database: Cloud Run and Cloud SQL

**English** | [Español](../../es/gcp/03-app-base-de-datos-privada/README.md)

A guestbook that anyone can open from the internet, backed by a PostgreSQL database with no public IP.

This lab is about the infrastructure. The [app](app/) is a small Python program whose only job is to use it, and its interface is in Spanish.

## Architecture

![Architecture diagram](images/architecture.png)

## Design decisions

- **Private services access over Private Service Connect:** a single VPC uses the database, so one peering is enough.
- **Reserved range chosen by hand:** `10.40.0.0/20`, instead of letting Google pick one. In a company it must not overlap with on-premises networks.
- **Network in Terraform, before the database exists:** the [code](terraform/) creates the VPC, the subnet, the range and the peering.
- **Password in Secret Manager:** it is not in the code, the image or the visible settings.
- **One identity for the app:** its service account has no project roles. It can only read that one secret.

The full walkthrough is in [HOWTO.md](HOWTO.md).

## Tests performed

**1. The app reaches the database.** The message is saved over the private path.

![Message saved](images/test-1-message.png)

**2. Canary.** Version 2 receives 50% of the visits. It shows the message written in version 1, because both use the same database.

![Traffic split](images/test-2-canary.png)
![Version 2 with the same message](images/test-2-version-2.png)

**3. Rollback.** All traffic goes back to version 1, with nothing to rebuild.

![All traffic on version 1](images/test-3-rollback.png)
![Version 1 again](images/test-3-version-1.png)

A rollback restores the app, not the data. Data needs backups.

## Problem found

| Symptom | Cause | Fix |
|---|---|---|
| `terraform apply` created three resources and failed on the peering with a 403 | Cloud Resource Manager API disabled | Enable it and apply again: Terraform only created what was missing |

## What I would change for production

- High availability, backups with point-in-time recovery, and deletion protection on Cloud SQL
- Load balancer with Cloud Armor in front of Cloud Run
- A database user limited to its own table, or IAM authentication
- Egress firewall rules, because any machine in this VPC has a route to the database
- Vulnerability scanning on the images

## Cost

About $0.01 per hour for the smallest Cloud SQL instance, in January 2027. It is charged while it exists, even with no visits. Delete it the same day.
