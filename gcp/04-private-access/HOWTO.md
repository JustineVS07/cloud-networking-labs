# How-to: PGA and PSC

**English** | [Español](../../es/gcp/04-acceso-privado/HOWTO.md)

Terraform creates the networks. The endpoints, the DNS zone, the load balancer and the published service are created in the console. Run the commands from this folder.

| | Client | Provider |
|---|---|---|
| Subnet | `10.50.0.0/24` | `10.50.0.0/24`, the same on purpose |
| SNAT subnet | | `10.70.0.0/28` |

## 1. Networks with Terraform

```bash
cd terraform
export TF_VAR_project_id=$(gcloud config get-value project)
gcloud services enable compute.googleapis.com storage.googleapis.com \
  servicedirectory.googleapis.com dns.googleapis.com

terraform init
terraform apply
cd ..
```

To see the failure first, set `private_ip_google_access = false` in `terraform/client.tf` before applying, and change it to `true` in step 2.

## 2. Private Google Access

A private bucket with one file, and a service account that can only read it:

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

Create `vm-cliente` in `us-east1-b`: e2-micro, Debian, `subnet-cliente`, External IPv4 **None**, network tag `ssh-iap` and service account `sa-cliente`. Connect with the SSH button, which goes through IAP, and test:

```bash
curl -m 5 -s -o /dev/null -w "%{http_code}\n" https://storage.googleapis.com
```

`000` with PGA off, and an HTTP code such as `400` with PGA on.

## 3. Private Service Connect for Google APIs

Private Service Connect > Connected endpoints > Connect endpoint:

- Target **All Google APIs**, name `apisclientes` (only lowercase letters and numbers)
- Network `vpc-cliente`, new IP `ip-psc-apis` = `10.60.0.10`. It must be **outside** every subnet range

Then create a **private** Cloud DNS zone `googleapis-privado` for `googleapis.com`, visible from `vpc-cliente`, with two records:

| Name | Type | Value |
|---|---|---|
| *(empty)* | A | `10.60.0.10` |
| `*` | CNAME | `googleapis.com.` |

![Private DNS zone](images/step-3-dns-zone.png)

From the VM, the first command returns `204` and the second one returns `10.60.0.10`:

```bash
curl -m 5 -s -o /dev/null -w "%{http_code}\n" http://10.60.0.10/generate_204
getent ahostsv4 storage.googleapis.com
```

The endpoint also gets its own automatic name:

![Automatic DNS name](images/test-2-automatic-dns.png)

## 4. The provider's service

Peering comes first, to see it fail. The first side stays inactive and the second one is rejected, so delete the first:

```bash
gcloud compute networks peerings create cliente-a-proveedor \
  --network=vpc-cliente --peer-network=vpc-proveedor
gcloud compute networks peerings create proveedor-a-cliente \
  --network=vpc-proveedor --peer-network=vpc-cliente

gcloud compute networks peerings delete cliente-a-proveedor --network=vpc-cliente
```

The server does not need internet, because Debian already includes Python:

```bash
gcloud compute instances create vm-proveedor --zone=us-east1-b \
  --machine-type=e2-micro --subnet=subnet-proveedor --no-address \
  --tags=web-proveedor --no-service-account --no-scopes \
  --metadata-from-file=startup-script=provider/web.sh

gcloud compute instance-groups unmanaged create grupo-proveedor --zone=us-east1-b
gcloud compute instance-groups unmanaged add-instances grupo-proveedor \
  --zone=us-east1-b --instances=vm-proveedor
```

Load balancing > Create > Network Load Balancer, **passthrough** and **internal**: `lb-proveedor`, network `vpc-proveedor`, backend `grupo-proveedor`, TCP health check on port 80, frontend in `subnet-proveedor` on port 80.

![Load balancer healthy](images/step-4-load-balancer.png)

## 5. Publish and connect

**Provider:** Published services > Publish service

- Load balancer `lb-proveedor`, service name `servicio-web`, subnet `subnet-psc-nat`
- Accept connections from selected projects, with a limit of 10

**Client:** Connected endpoints > Connect endpoint

- Target **Published service**: `projects/PROJECT_ID/regions/us-east1/serviceAttachments/servicio-web`
- Name `web-proveedor`, subnet `subnet-cliente`, new IP `ip-web-proveedor` = `10.50.0.100`. This one is **inside** the subnet

![Published service](images/step-5-published-service.png)
![Both endpoints accepted](images/step-5-endpoints.png)

From the VM, `curl http://10.50.0.100` shows the source IP that the provider sees.

## 6. Cleanup

Delete first what uses other resources:

```bash
gcloud compute forwarding-rules delete web-proveedor --region=us-east1
gcloud compute forwarding-rules delete apisclientes --global
gcloud compute service-attachments delete servicio-web --region=us-east1
```

Then delete `lb-proveedor` and `hc-proveedor` in Load balancing. The instance group cannot be deleted before that.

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

Check with `gcloud compute forwarding-rules list` and `gcloud compute instances list`: both must be empty.
