# How-to: Cloud Run con una base privada en Cloud SQL

[English](../../../gcp/03-private-database-app/HOWTO.md) | **Español**

Terraform crea la red. Lo demás se hace por consola, salvo los comandos que aparecen aquí. Se ejecutan desde la carpeta [`gcp/03-private-database-app`](../../../gcp/03-private-database-app/).

## 1. Red con Terraform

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

El plan debe decir `4 to add`. El peering se crea de último, porque necesita la VPC y el rango.

![Peering activo](../../../gcp/03-private-database-app/images/step-1-peering.png)

## 2. Cloud SQL

SQL > Create instance > PostgreSQL:

- Edición **Enterprise**, instance ID `db-libro`, región `us-east1`, **Single zone**
- Shared core, la más pequeña, con 10 GB de disco
- Connections: **Private IP** con **Private Service Access**, red `vpc-libro`, rango `rango-sql`. **Public IP** desmarcada
- Backups y deletion protection apagados, solo porque es un laboratorio

![Configuración de conexiones](../../../gcp/03-private-database-app/images/step-2-connections.png)

La instancia toma su IP del rango reservado:

![IP privada de la instancia](../../../gcp/03-private-database-app/images/step-2-private-ip.png)

Después se crea la base `visitas` en Databases.

## 3. Contraseña y usuario de la base

La misma contraseña va en dos sitios: Secret Manager, de donde la lee la app, y Cloud SQL, que la comprueba. Nunca sale en pantalla.

```bash
PASSWORD="$(openssl rand -hex 12)-Kz7"
printf '%s' "$PASSWORD" | gcloud secrets create libro-db-password --data-file=-
gcloud sql users create app --instance=db-libro --password="$PASSWORD"
unset PASSWORD
```

![Usuarios de la base](../../../gcp/03-private-database-app/images/step-3-users.png)

## 4. Identidad de la app

- IAM & Admin > Service Accounts: crear `sa-libro` **sin roles**
- Secret Manager > `libro-db-password` > Permissions: darle a `sa-libro` el rol **Secret Manager Secret Accessor**

La columna Inheritance vacía indica que el permiso está en el secreto, no en el proyecto.

![Permisos del secreto](../../../gcp/03-private-database-app/images/step-4-secret-permissions.png)

## 5. Imagen del contenedor

Crear el repositorio `repo-libro` en Artifact Registry: formato Docker, región `us-east1`. Después, construir:

```bash
PROJECT_ID=$(gcloud config get-value project)
gcloud builds submit app \
  --tag us-east1-docker.pkg.dev/$PROJECT_ID/repo-libro/libro:v1
```

![Imagen en Artifact Registry](../../../gcp/03-private-database-app/images/step-5-image.png)

## 6. Cloud Run

Desplegar `libro:v1` como el servicio `app-libro` en `us-east1`, con acceso público, puerto 8080 y entre 0 y 2 instancias.

**Security:** service account `sa-libro`.

![Identidad del servicio](../../../gcp/03-private-database-app/images/step-6-identity.png)

**Variables:** en `DB_HOST` va la IP privada de tu propia instancia.

| Name | Value |
|---|---|
| `DB_HOST` | `10.40.0.3` |
| `DB_NAME` | `visitas` |
| `DB_USER` | `app` |

`DB_PASSWORD` viene del secreto `libro-db-password`, versión `latest`.

![Variables y secreto](../../../gcp/03-private-database-app/images/step-6-variables.png)

**Networking:** enviar el tráfico directamente a `vpc-libro` y `subnet-libro`, solo para IPs privadas.

![Direct VPC egress](../../../gcp/03-private-database-app/images/step-6-networking.png)

## 7. Canary y rollback

```bash
sed -i 's/Libro de visitas/Libro de visitas v2/g' app/main.py
gcloud builds submit app \
  --tag us-east1-docker.pkg.dev/$PROJECT_ID/repo-libro/libro:v2

gcloud run deploy app-libro --region us-east1 --no-traffic \
  --image us-east1-docker.pkg.dev/$PROJECT_ID/repo-libro/libro:v2
```

- **Canary:** Revision History > Manage traffic > repartir 50% y 50%
- **Rollback:** Manage traffic > Send all traffic to one revision > la primera

## 8. Limpieza

```bash
PROJECT_ID=$(gcloud config get-value project)
gcloud run services delete app-libro --region=us-east1
gcloud sql instances delete db-libro
gcloud artifacts repositories delete repo-libro --location=us-east1
gcloud secrets delete libro-db-password
gcloud iam service-accounts delete sa-libro@$PROJECT_ID.iam.gserviceaccount.com
```

Cloud SQL es el que cobra por hora: conviene comprobarlo con `gcloud sql instances list`.

La red no cuesta nada. Google puede tardar unos días en soltar el peering después de borrar la base, así que `terraform destroy` se ejecuta más tarde. Hasta entonces hay que guardar el archivo `terraform.tfstate`, y nunca publicarlo.
