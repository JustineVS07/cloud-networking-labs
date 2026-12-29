# How-to: private, highly available website on GCP

**English** | [Español](../../es/gcp/01-web-alta-disponibilidad/HOWTO.md)

## What was built

A public website served by two VMs with no public IP. It keeps working if a server goes down or nginx dies.

**Path of a request:** user → load balancer public IP → a healthy VM → the page, which the VM copied from the bucket at boot.

| Component | Purpose | Networking equivalent | Scope |
| --- | --- | --- | --- |
| VPC `vpc-tienda` | Private network | Internal network, no VLANs | Global |
| Subnet `10.20.0.0/24` | VM addresses | Subnet | Regional |
| Cloud Router + Cloud NAT | Outbound internet without public IPs | PAT / NAT overload | Regional |
| Firewall rules | Inbound to each VM, stateful | ACL, but per VM | Global |
| IAP | SSH verified with a Google account | Jump server or VPN | Google service |
| Bucket | Keeps `index.html` outside the VMs | File server | Regional |
| Service account + role | The VM can only read the bucket | Least-privilege user | Project |
| Instance template | Mold for each VM | Configuration template | Regional |
| MIG `mig-web` | Keeps 2 VMs and replaces them | Automatic redundancy | Regional |
| Load balancer | Single public entry point | F5 with VIP and pool | Global |

## Console walkthrough

The screenshots come from a later run with `deploy.sh`, so some resource names differ from the text.

The order is network → security → data and identity → servers → entry point. The startup script runs when the VM is born, so the NAT, the bucket and the permission must already exist.

### 1. VPC and subnet

VPC network > VPC networks > Create VPC network.

- Name `vpc-tienda`, subnet mode **Custom**
- Subnet in `us-east1`, range `10.20.0.0/24`
- Private Google Access **On**, Flow logs **Off**

When a public NAT covers the subnet, Google enables Private Google Access automatically. Without NAT, it must be enabled by hand.

![Subnet](images/step-1-subnet.png)

### 2. Cloud NAT

Network services > Cloud NAT > Create.

- Type **Public**, network `vpc-tienda`, region `us-east1`
- Create a new Cloud Router there

![Cloud NAT gateway](images/step-2-nat.png)

### 3. Firewall

VPC network > Firewall > Create firewall rule. Both rules: network `vpc-tienda`, Ingress, Allow, priority `1000`, target tag `web`.

| Rule | Source ranges | Port |
| --- | --- | --- |
| SSH from IAP | `35.235.240.0/20` | TCP 22 |
| HTTP from the LB and health checks | `130.211.0.0/22` and `35.191.0.0/16` | TCP 80 |

![Firewall rules](images/step-3-firewall.png)

### 4. Bucket

Cloud Storage > Buckets > Create, in `us-east1`.

- Enforce public access prevention on, **Uniform** access
- Upload `index.html`:

```html
<h1>TiendaJVS</h1>
<p>Servidor: SERVIDOR</p>
```

### 5. Service account

1. IAM & Admin > Service Accounts > Create, with **no role** at project level.
2. In the bucket: Permissions > Grant access, with the account email and the **Storage Object Viewer** role.

![Bucket permissions](images/step-5-bucket-permissions.png)

### 6. Instance template

Compute Engine > Instance templates > Create.

- Regional `us-east1`, `e2-micro`, Debian, 10 GB standard disk
- The service account from step 5
- Network tag `web`, network `vpc-tienda`, External IPv4 **None**
- Management > Startup script:

```bash
#!/bin/bash
apt-get update && apt-get install -y nginx
gcloud storage cp gs://YOUR_BUCKET/index.html /var/www/html/index.html
sed -i "s/SERVIDOR/$(hostname)/" /var/www/html/index.html
```

A template cannot be edited: to fix a mistake, create a new one and assign it to the group.

### 7. Managed instance group with autohealing

Compute Engine > Instance groups > New managed instance group (stateless).

- Name `mig-web`, Multiple zones, `us-east1`, 2 instances, autoscaling Off
- Named port `http` → `80`
- Autohealing with `hc-autohealing`: HTTP, port `80`, path `/`, interval 10 s, timeout 5 s, unhealthy threshold 3
- Initial delay `300` seconds. If it is too short, the group recreates the VMs before nginx finishes installing.

Before moving on, SSH into a VM and test `curl localhost`.

![VMs with no external IP](images/step-7-vms.png)

![Group with autohealing](images/step-7-mig-autohealing.png)

### 8. Load balancer

Network services > Load balancing > Application Load Balancer, public and global.

- Frontend: HTTP, port `80`, ephemeral IP
- Backend `backend-service-tienda`: group `mig-web`, named port `http`, port `80`
- Health check `hc-lb`: HTTP, port `80`, path `/`
- Cloud CDN unchecked and Cloud Armor set to None, to avoid extra cost

The status can take several minutes to turn healthy.

![Load balancer with 2 of 2 healthy](images/step-8-load-balancer.png)

## The same with the CLI

Run in Cloud Shell, block by block. If the session closes, set the variables again. These are the same commands as in `deploy.sh`, which was tested on Google Cloud.

### Variables and APIs

```bash
export REGION=us-east1
export BUCKET=YOUR_BUCKET
export PROJECT_ID=$(gcloud config get-value project)
export SA=sa-web@$PROJECT_ID.iam.gserviceaccount.com
gcloud services enable compute.googleapis.com iap.googleapis.com iam.googleapis.com
```

### Network and NAT

```bash
gcloud compute networks create vpc-tienda --subnet-mode=custom
gcloud compute networks subnets create subnet-app --network=vpc-tienda \
  --region=$REGION --range=10.20.0.0/24 --enable-private-ip-google-access
gcloud compute routers create router-tienda --network=vpc-tienda --region=$REGION
gcloud compute routers nats create nat-tienda --router=router-tienda --region=$REGION \
  --auto-allocate-nat-external-ips --nat-all-subnet-ip-ranges
```

### Firewall rules

```bash
gcloud compute firewall-rules create allow-iap-ssh --network=vpc-tienda \
  --allow=tcp:22 --source-ranges=35.235.240.0/20 --target-tags=web
gcloud compute firewall-rules create allow-lb --network=vpc-tienda \
  --allow=tcp:80 --source-ranges=130.211.0.0/22,35.191.0.0/16 --target-tags=web
```

### Bucket and permission

```bash
echo '<h1>TiendaJVS</h1><p>Servidor: SERVIDOR</p>' > index.html
gcloud storage buckets create gs://$BUCKET --location=$REGION \
  --uniform-bucket-level-access --public-access-prevention
gcloud storage cp index.html gs://$BUCKET/
gcloud iam service-accounts create sa-web
gcloud storage buckets add-iam-policy-binding gs://$BUCKET \
  --member="serviceAccount:$SA" --role=roles/storage.objectViewer
```

If the last command says the account does not exist, wait a minute and repeat it.

### Template and group

First save the script from step 6 as `startup.sh`, with the real bucket name.

```bash
gcloud compute instance-templates create tpl-web --machine-type=e2-micro \
  --image-family=debian-12 --image-project=debian-cloud \
  --region=$REGION --network=vpc-tienda --subnet=subnet-app --no-address --tags=web \
  --service-account=$SA --scopes=cloud-platform \
  --metadata-from-file=startup-script=startup.sh
gcloud compute health-checks create http hc-autohealing --port=80 --request-path=/ \
  --check-interval=10s --timeout=5s --healthy-threshold=2 --unhealthy-threshold=3
gcloud compute instance-groups managed create mig-web --template=tpl-web --size=2 \
  --region=$REGION --health-check=hc-autohealing --initial-delay=300
gcloud compute instance-groups managed set-named-ports mig-web \
  --named-ports=http:80 --region=$REGION
```

### Load balancer commands

```bash
gcloud compute health-checks create http hc-lb --port=80 --request-path=/
gcloud compute backend-services create be-web --global --protocol=HTTP \
  --port-name=http --health-checks=hc-lb --load-balancing-scheme=EXTERNAL_MANAGED
gcloud compute backend-services add-backend be-web --global \
  --instance-group=mig-web --instance-group-region=$REGION
gcloud compute url-maps create lb-web --default-service=be-web
gcloud compute target-http-proxies create proxy-web --url-map=lb-web
gcloud compute forwarding-rules create fr-web --global \
  --load-balancing-scheme=EXTERNAL_MANAGED --target-http-proxy=proxy-web --ports=80
gcloud compute forwarding-rules describe fr-web --global --format="value(IPAddress)"
```

### Delete everything with the CLI

```bash
gcloud compute forwarding-rules delete fr-web --global -q
gcloud compute target-http-proxies delete proxy-web -q
gcloud compute url-maps delete lb-web -q
gcloud compute backend-services delete be-web --global -q
gcloud compute instance-groups managed delete mig-web --region=$REGION -q
gcloud compute health-checks delete hc-lb hc-autohealing --global -q
gcloud compute instance-templates delete tpl-web -q
gcloud compute routers delete router-tienda --region=$REGION -q
gcloud compute firewall-rules delete allow-iap-ssh allow-lb -q
gcloud compute networks subnets delete subnet-app --region=$REGION -q
gcloud compute networks delete vpc-tienda -q
gcloud storage rm --recursive gs://$BUCKET
gcloud iam service-accounts delete $SA -q
```

## Tests

The site recovered on its own from both failures: a deleted VM and a stopped nginx.

To watch the balancing live from Cloud Shell:

```bash
while true; do curl -s -m 3 http://LB_IP | grep Servidor || echo "FAIL"; sleep 1; done
```

| Test | How to trigger it | Who detects it | What happens |
| --- | --- | --- | --- |
| A server dies | `gcloud compute instances delete NAME --zone=ZONE` | The MIG counts 1 of 2 | Creates the replacement |
| The application dies | `sudo systemctl stop nginx` on a VM | Autohealing health check | Recreates the VM |

The console does not allow deleting a VM managed by a group, so the first test uses the CLI.

To confirm the replacement, compare the last start time. A VM recreated by autohealing keeps its name and its creation time:

```bash
gcloud compute instances list --format="table(name,lastStartTimestamp)"
```

**The LB steers away, the MIG repairs.** The load balancer stops sending traffic to the sick VM, but never creates VMs.

## Troubleshooting

**Timeout = network. 403 = IAM.** A timeout means the destination was never reached; a 403 means it was reached but permission is missing.

| Symptom | Suspect | Where to look |
| --- | --- | --- |
| 0 of 2 healthy and `curl localhost` responds | Firewall, tag or health check | Rule ranges, network and target tag; VM tag; port and path |
| `curl localhost` gives connection refused | nginx was not installed | Cloud NAT and the startup script log |
| "Welcome to nginx" shows up | The page was not copied | Bucket name and role |
| 403 when reading the bucket | IAM | Storage Object Viewer role on the bucket |
| SSH does not connect | IAP | `35.235.240.0/20` rule, tag and network |
| VMs are recreated endlessly | Autohealing | Firewall rule and initial delay |

Startup script log, inside the VM:

```bash
sudo journalctl -u google-startup-scripts --no-pager | tail -30
```

### Real case from this lab

The LB showed both VMs as unhealthy with TCP health checks. They turned healthy after switching the checks to HTTP.

The cause was not confirmed. The autohealing health check also failed on both VMs, and the group recreated at least one. The problem was in the VMs or in the traffic to them, not in the LB. HTTP is still the better choice, because it also catches a page returning a 500 error.

## Cleanup

Delete roughly in reverse order. The first three consume the most credit.

1. Load balancer, with its backend service and `hc-lb`
2. Instance group `mig-web` (the group, not the VMs)
3. Cloud NAT, then the Cloud Router
4. Health check `hc-autohealing`
5. Instance template
6. Firewall rules
7. VPC, which also deletes the subnet
8. Bucket and service account

Verification:

```bash
gcloud compute forwarding-rules list
gcloud compute instances list
gcloud compute disks list
gcloud compute addresses list
gcloud compute routers list
gcloud compute health-checks list
gcloud storage ls
```

The first six should say `Listed 0 items`. The last one returns a "matched no objects" error when there are no buckets left, which is expected.

## Review questions

1. If the VMs have no public IP, why can the user see the page?
2. Why does the HTTP rule use Google ranges and not the load balancer IP?
3. What is the difference between the LB health check and the autohealing one?
4. What happens if the VMs are created before the NAT?
5. Why is the role granted on the bucket and not on the project?
