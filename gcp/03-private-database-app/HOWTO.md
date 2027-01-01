# How-to: Cloud Run with a private Cloud SQL database

**English** | [Español](../../es/gcp/03-app-base-de-datos-privada/HOWTO.md)

Terraform creates the network. Everything else is done in the console, except the commands shown here. Run them from this folder.

## 1. Network with Terraform

```bash
cd terraform
export TF_VAR_project_id=$(gcloud config get-value project)
gcloud services enable compute.googleapis.com cloudresourcemanager.googleapis.com \
  servicenetworking.googleapis.com sqladmin.googleapis.com secretmanager.googleapis.com \
  artifactregistry.googleapis.com cloudbuild.googleapis.com run.googleapis.com

terraform init
terraform plan
terraform apply
cd ..
```

The plan must show `4 to add`. The peering is created last, because it needs the VPC and the range.

![Active peering](images/step-1-peering.png)

## 2. Cloud SQL

SQL > Create instance > PostgreSQL:

- Edition **Enterprise**, instance ID `db-libro`, region `us-east1`, **Single zone**
- Shared core, the smallest one, with 10 GB of storage
- Connections: **Private IP** with **Private Service Access**, network `vpc-libro`, range `rango-sql`. **Public IP** cleared
- Backups and deletion protection off, only because this is a lab

![Connection settings](images/step-2-connections.png)

The instance takes its IP from the reserved range:

![Private IP of the instance](images/step-2-private-ip.png)

Then create the database `visitas` in Databases.

## 3. Password and database user

The same password goes to two places: Secret Manager, where the app reads it, and Cloud SQL, which checks it. It is never printed on screen.

```bash
PASSWORD="$(openssl rand -hex 12)-Kz7"
printf '%s' "$PASSWORD" | gcloud secrets create libro-db-password --data-file=-
gcloud sql users create app --instance=db-libro --password="$PASSWORD"
unset PASSWORD
```

![Database users](images/step-3-users.png)

## 4. Identity of the app

- IAM & Admin > Service Accounts: create `sa-libro` **with no roles**
- Secret Manager > `libro-db-password` > Permissions: grant `sa-libro` the role **Secret Manager Secret Accessor**

The empty Inheritance column shows that the permission is on the secret itself, not on the project.

![Permissions of the secret](images/step-4-secret-permissions.png)

## 5. Container image

Create the repository `repo-libro` in Artifact Registry: format Docker, region `us-east1`. Then build:

```bash
PROJECT_ID=$(gcloud config get-value project)
gcloud builds submit app \
  --tag us-east1-docker.pkg.dev/$PROJECT_ID/repo-libro/libro:v1
```

![Image in Artifact Registry](images/step-5-image.png)

## 6. Cloud Run

Deploy `libro:v1` as the service `app-libro` in `us-east1`, with public access, port 8080, and between 0 and 2 instances.

**Security:** service account `sa-libro`.

![Identity of the service](images/step-6-identity.png)

**Variables:** use the private IP of your own instance as `DB_HOST`.

| Name | Value |
|---|---|
| `DB_HOST` | `10.40.0.3` |
| `DB_NAME` | `visitas` |
| `DB_USER` | `app` |

`DB_PASSWORD` comes from the secret `libro-db-password`, version `latest`.

![Variables and secret](images/step-6-variables.png)

**Networking:** send traffic directly to `vpc-libro` and `subnet-libro`, only for private IPs.

![Direct VPC egress](images/step-6-networking.png)

## 7. Canary and rollback

```bash
sed -i 's/Libro de visitas/Libro de visitas v2/g' app/main.py
gcloud builds submit app \
  --tag us-east1-docker.pkg.dev/$PROJECT_ID/repo-libro/libro:v2

gcloud run deploy app-libro --region us-east1 --no-traffic \
  --image us-east1-docker.pkg.dev/$PROJECT_ID/repo-libro/libro:v2
```

- **Canary:** Revision History > Manage traffic > split 50% and 50%
- **Rollback:** Manage traffic > Send all traffic to one revision > the first one

## 8. Cleanup

```bash
PROJECT_ID=$(gcloud config get-value project)
gcloud run services delete app-libro --region=us-east1
gcloud sql instances delete db-libro
gcloud artifacts repositories delete repo-libro --location=us-east1
gcloud secrets delete libro-db-password
gcloud iam service-accounts delete sa-libro@$PROJECT_ID.iam.gserviceaccount.com
```

Cloud SQL is the one that charges by the hour, so check it with `gcloud sql instances list`.

The network has no cost. Google can take a few days to release the peering after the database is deleted, so run `terraform destroy` later. Keep the `terraform.tfstate` file until then, and never publish it.
