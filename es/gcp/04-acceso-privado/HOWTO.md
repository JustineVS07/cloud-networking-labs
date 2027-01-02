# How-to: PGA y PSC

[English](../../../gcp/04-private-access/HOWTO.md) | **Español**

Terraform crea las redes. Los endpoints, la zona DNS, el load balancer y el servicio publicado se crean por consola. Los comandos se ejecutan desde la carpeta [`gcp/04-private-access`](../../../gcp/04-private-access/).

| | Cliente | Proveedor |
|---|---|---|
| Subnet | `10.50.0.0/24` | `10.50.0.0/24`, la misma a propósito |
| Subnet de SNAT | | `10.70.0.0/28` |

## 1. Redes con Terraform

```bash
cd terraform
export TF_VAR_project_id=$(gcloud config get-value project)
gcloud services enable compute.googleapis.com storage.googleapis.com \
  servicedirectory.googleapis.com dns.googleapis.com

terraform init
terraform apply
cd ..
```

Para ver primero la falla, pon `private_ip_google_access = false` en `terraform/client.tf` antes de aplicar, y cámbialo a `true` en el paso 2.

## 2. Private Google Access

Un bucket privado con un archivo, y una service account que solo puede leerlo:

```bash
PROJECT_ID=$(gcloud config get-value project)
BUCKET=acceso-privado-$(openssl rand -hex 4)
echo $BUCKET > bucket.txt

gcloud iam service-accounts create sa-cliente
gcloud storage buckets create gs://$BUCKET --location=us-east1 \
  --uniform-bucket-level-access --public-access-prevention
echo "Hola desde el bucket" | gcloud storage cp - gs://$BUCKET/hola.txt
gcloud storage buckets add-iam-policy-binding gs://$BUCKET \
  --member=serviceAccount:sa-cliente@$PROJECT_ID.iam.gserviceaccount.com \
  --role=roles/storage.objectViewer
```

Crear `vm-cliente` en `us-east1-b`: e2-micro, Debian, `subnet-cliente`, External IPv4 **None**, network tag `ssh-iap` y service account `sa-cliente`. Entrar con el botón SSH, que pasa por IAP, y probar:

```bash
curl -m 5 -s -o /dev/null -w "%{http_code}\n" https://storage.googleapis.com
```

`000` con PGA apagado, y un código HTTP como `400` con PGA encendido.

## 3. Private Service Connect hacia las APIs de Google

Private Service Connect > Connected endpoints > Connect endpoint:

- Target **All Google APIs**, nombre `apisclientes` (solo minúsculas y números)
- Red `vpc-cliente`, IP nueva `ip-psc-apis` = `10.60.0.10`. Debe estar **fuera** de todos los rangos de subnets

Después, crear en Cloud DNS una zona **privada** `googleapis-privado` para `googleapis.com`, visible desde `vpc-cliente`, con dos registros:

| Nombre | Tipo | Valor |
|---|---|---|
| *(vacío)* | A | `10.60.0.10` |
| `*` | CNAME | `googleapis.com.` |

![Zona DNS privada](../../../gcp/04-private-access/images/step-3-dns-zone.png)

Desde la VM, el primer comando devuelve `204` y el segundo, `10.60.0.10`:

```bash
curl -m 5 -s -o /dev/null -w "%{http_code}\n" http://10.60.0.10/generate_204
getent ahostsv4 storage.googleapis.com
```

El endpoint recibe además su propio nombre automático:

![Nombre DNS automático](../../../gcp/04-private-access/images/test-2-automatic-dns.png)

## 4. El servicio del proveedor

Primero el peering, para verlo fallar. El primer lado queda inactivo y el segundo es rechazado, así que se borra el primero:

```bash
gcloud compute networks peerings create cliente-a-proveedor \
  --network=vpc-cliente --peer-network=vpc-proveedor
gcloud compute networks peerings create proveedor-a-cliente \
  --network=vpc-proveedor --peer-network=vpc-cliente

gcloud compute networks peerings delete cliente-a-proveedor --network=vpc-cliente
```

El servidor no necesita internet, porque Debian ya trae Python:

```bash
gcloud compute instances create vm-proveedor --zone=us-east1-b \
  --machine-type=e2-micro --subnet=subnet-proveedor --no-address \
  --tags=web-proveedor --no-service-account --no-scopes \
  --metadata-from-file=startup-script=provider/web.sh

gcloud compute instance-groups unmanaged create grupo-proveedor --zone=us-east1-b
gcloud compute instance-groups unmanaged add-instances grupo-proveedor \
  --zone=us-east1-b --instances=vm-proveedor
```

Load balancing > Create > Network Load Balancer, **passthrough** e **internal**: `lb-proveedor`, red `vpc-proveedor`, backend `grupo-proveedor`, health check TCP en el puerto 80, frontend en `subnet-proveedor`, puerto 80.

![Load balancer healthy](../../../gcp/04-private-access/images/step-4-load-balancer.png)

## 5. Publicar y conectar

**Proveedor:** Published services > Publish service

- Load balancer `lb-proveedor`, nombre `servicio-web`, subnet `subnet-psc-nat`
- Aceptar conexiones de proyectos seleccionados, con límite de 10

**Cliente:** Connected endpoints > Connect endpoint

- Target **Published service**: `projects/PROJECT_ID/regions/us-east1/serviceAttachments/servicio-web`
- Nombre `web-proveedor`, subnet `subnet-cliente`, IP nueva `ip-web-proveedor` = `10.50.0.100`. Esta va **dentro** de la subnet

![Servicio publicado](../../../gcp/04-private-access/images/step-5-published-service.png)
![Los dos endpoints aceptados](../../../gcp/04-private-access/images/step-5-endpoints.png)

Desde la VM, `curl http://10.50.0.100` muestra la IP de origen que ve el proveedor.

## 6. Limpieza

Primero se borra lo que usa otros recursos:

```bash
gcloud compute forwarding-rules delete web-proveedor --region=us-east1
gcloud compute forwarding-rules delete apisclientes --global
gcloud compute service-attachments delete servicio-web --region=us-east1
```

Después, `lb-proveedor` y `hc-proveedor` en Load balancing. Antes de eso, el grupo de instancias no se puede borrar.

```bash
gcloud compute instance-groups unmanaged delete grupo-proveedor --zone=us-east1-b
gcloud compute instances delete vm-cliente vm-proveedor --zone=us-east1-b
gcloud compute addresses delete ip-web-proveedor --region=us-east1
gcloud compute addresses delete ip-psc-apis --global

gcloud dns record-sets delete googleapis.com. --type=A --zone=googleapis-privado
gcloud dns record-sets delete "*.googleapis.com." --type=CNAME --zone=googleapis-privado
gcloud dns managed-zones delete googleapis-privado

gcloud storage rm -r gs://$(cat bucket.txt)
gcloud iam service-accounts delete sa-cliente@$(gcloud config get-value project).iam.gserviceaccount.com

cd terraform && terraform destroy
```

Comprobar con `gcloud compute forwarding-rules list` y `gcloud compute instances list`: los dos deben salir vacíos.
