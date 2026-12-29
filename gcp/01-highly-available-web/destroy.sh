#!/bin/bash
# Deletes the whole lab, roughly in reverse. Usage: BUCKET=my-bucket bash destroy.sh
# No "set -e": if something is already gone, keep going.
: "${BUCKET:?Set BUCKET to the name used in deploy.sh}"
REGION=us-east1
PROJECT_ID=$(gcloud config get-value project)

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
gcloud storage rm --recursive "gs://$BUCKET"
gcloud iam service-accounts delete "sa-web@$PROJECT_ID.iam.gserviceaccount.com" -q
