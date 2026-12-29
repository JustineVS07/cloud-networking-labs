#!/bin/bash
# Creates the whole lab. Usage: BUCKET=unique-name bash deploy.sh
set -euo pipefail
: "${BUCKET:?Set BUCKET to a globally unique name}"
REGION=us-east1
PROJECT_ID=$(gcloud config get-value project)
SA="sa-web@$PROJECT_ID.iam.gserviceaccount.com"

# 1. APIs
gcloud services enable compute.googleapis.com iap.googleapis.com iam.googleapis.com

# 2. Network and outbound internet
gcloud compute networks create vpc-tienda --subnet-mode=custom
gcloud compute networks subnets create subnet-app --network=vpc-tienda \
  --region=$REGION --range=10.20.0.0/24 --enable-private-ip-google-access
gcloud compute routers create router-tienda --network=vpc-tienda --region=$REGION
gcloud compute routers nats create nat-tienda --router=router-tienda --region=$REGION \
  --auto-allocate-nat-external-ips --nat-all-subnet-ip-ranges

# 3. Firewall: SSH only from IAP, HTTP only from the LB and health checks
gcloud compute firewall-rules create allow-iap-ssh --network=vpc-tienda \
  --allow=tcp:22 --source-ranges=35.235.240.0/20 --target-tags=web
gcloud compute firewall-rules create allow-lb --network=vpc-tienda \
  --allow=tcp:80 --source-ranges=130.211.0.0/22,35.191.0.0/16 --target-tags=web

# 4. Private bucket and page
gcloud storage buckets create "gs://$BUCKET" --location=$REGION \
  --uniform-bucket-level-access --public-access-prevention
gcloud storage cp index.html "gs://$BUCKET/"

# 5. Identity: read-only, on this bucket only
gcloud iam service-accounts create sa-web
sleep 20
gcloud storage buckets add-iam-policy-binding "gs://$BUCKET" \
  --member="serviceAccount:$SA" --role=roles/storage.objectViewer

# 6. VM template
cat > startup.sh << EOF
#!/bin/bash
apt-get update && apt-get install -y nginx
gcloud storage cp gs://$BUCKET/index.html /var/www/html/index.html
sed -i "s/SERVIDOR/\$(hostname)/" /var/www/html/index.html
EOF
gcloud compute instance-templates create tpl-web --machine-type=e2-micro \
  --image-family=debian-12 --image-project=debian-cloud \
  --region=$REGION --network=vpc-tienda --subnet=subnet-app --no-address --tags=web \
  --service-account="$SA" --scopes=cloud-platform \
  --metadata-from-file=startup-script=startup.sh

# 7. Group of 2 VMs with autohealing
gcloud compute health-checks create http hc-autohealing --port=80 --request-path=/ \
  --check-interval=10s --timeout=5s --healthy-threshold=2 --unhealthy-threshold=3
gcloud compute instance-groups managed create mig-web --template=tpl-web --size=2 \
  --region=$REGION --health-check=hc-autohealing --initial-delay=300
gcloud compute instance-groups managed set-named-ports mig-web \
  --named-ports=http:80 --region=$REGION

# 8. Load balancer
gcloud compute health-checks create http hc-lb --port=80 --request-path=/ \
  --check-interval=5s --timeout=5s
gcloud compute backend-services create be-web --global --protocol=HTTP \
  --port-name=http --health-checks=hc-lb --load-balancing-scheme=EXTERNAL_MANAGED
gcloud compute backend-services add-backend be-web --global \
  --instance-group=mig-web --instance-group-region=$REGION
gcloud compute url-maps create lb-web --default-service=be-web
gcloud compute target-http-proxies create proxy-web --url-map=lb-web
gcloud compute forwarding-rules create fr-web --global \
  --load-balancing-scheme=EXTERNAL_MANAGED --target-http-proxy=proxy-web --ports=80

echo "Load balancer IP:"
gcloud compute forwarding-rules describe fr-web --global --format="value(IPAddress)"
