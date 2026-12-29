# How-to: web privada con alta disponibilidad en GCP

[English](../../../gcp/01-highly-available-web/HOWTO.md) | **Español**

## Qué se construyó

Una web pública servida por dos VMs sin IP pública. Sigue funcionando si se cae un servidor o si muere nginx.

**Recorrido de una visita:** usuario → IP pública del load balancer → una VM sana → la página, que la VM copió del bucket al arrancar.

| Pieza | Para qué sirve | Equivalente en redes | Alcance |
| --- | --- | --- | --- |
| VPC `vpc-tienda` | Red privada | Red interna, sin VLANs | Global |
| Subnet `10.20.0.0/24` | IPs de las VMs | Subred | Regional |
| Cloud Router + Cloud NAT | Salida a internet sin IP pública | PAT / NAT overload | Regional |
| Reglas de firewall | Entrada a cada VM, stateful | ACL, pero por VM | Global |
| IAP | SSH validado con cuenta de Google | Jump server o VPN | Servicio de Google |
| Bucket | Guarda `index.html` fuera de las VMs | Servidor de archivos | Regional |
| Service account + rol | La VM solo puede leer el bucket | Usuario con permisos mínimos | Proyecto |
| Instance template | Molde de cada VM | Plantilla de configuración | Regional |
| MIG `mig-web` | Mantiene 2 VMs y las repone | Redundancia automática | Regional |
| Load balancer | Única entrada pública | F5 con VIP y pool | Global |

## Paso a paso por GUI

Las capturas son de una ejecución posterior con `deploy.sh`, así que algunos nombres cambian respecto al texto.

El orden es red → seguridad → datos e identidad → servidores → entrada. El script corre cuando nace la VM, así que el NAT, el bucket y el permiso deben existir antes.

### 1. VPC y subnet

VPC network > VPC networks > Create VPC network.

- Name `vpc-tienda`, subnet mode **Custom**
- Subnet en `us-east1`, rango `10.20.0.0/24`
- Private Google Access **On**, Flow logs **Off**

Cuando un NAT público cubre la subnet, Google activa Private Google Access automáticamente. Sin NAT, hay que activarlo a mano.

![Subnet](../../../gcp/01-highly-available-web/images/step-1-subnet.png)

### 2. Cloud NAT

Network services > Cloud NAT > Create.

- Tipo **Public**, red `vpc-tienda`, región `us-east1`
- Crear un Cloud Router nuevo ahí mismo

![Gateway de Cloud NAT](../../../gcp/01-highly-available-web/images/step-2-nat.png)

### 3. Firewall

VPC network > Firewall > Create firewall rule. Ambas reglas: red `vpc-tienda`, Ingress, Allow, prioridad `1000`, target tag `web`.

| Regla | Rangos de origen | Puerto |
| --- | --- | --- |
| SSH desde IAP | `35.235.240.0/20` | TCP 22 |
| HTTP desde el LB y los health checks | `130.211.0.0/22` y `35.191.0.0/16` | TCP 80 |

![Reglas de firewall](../../../gcp/01-highly-available-web/images/step-3-firewall.png)

### 4. Bucket

Cloud Storage > Buckets > Create, en `us-east1`.

- Enforce public access prevention activado, acceso **Uniform**
- Subir `index.html`:

```html
<h1>TiendaJVS</h1>
<p>Servidor: SERVIDOR</p>
```

### 5. Service account

1. IAM & Admin > Service Accounts > Create, **sin rol** a nivel de proyecto.
2. En el bucket: Permissions > Grant access, con el email de la cuenta y el rol **Storage Object Viewer**.

![Permisos del bucket](../../../gcp/01-highly-available-web/images/step-5-bucket-permissions.png)

### 6. Instance template

Compute Engine > Instance templates > Create.

- Regional `us-east1`, `e2-micro`, Debian, disco estándar de 10 GB
- Service account creada en el paso 5
- Network tag `web`, red `vpc-tienda`, External IPv4 **None**
- Management > Startup script:

```bash
#!/bin/bash
apt-get update && apt-get install -y nginx
gcloud storage cp gs://TU_BUCKET/index.html /var/www/html/index.html
sed -i "s/SERVIDOR/$(hostname)/" /var/www/html/index.html
```

Un template no se edita: si algo está mal, se crea otro y se asigna al grupo.

### 7. Managed instance group con autohealing

Compute Engine > Instance groups > New managed instance group (stateless).

- Name `mig-web`, Multiple zones, `us-east1`, 2 instancias, autoscaling Off
- Named port `http` → `80`
- Autohealing con `hc-autohealing`: HTTP, puerto `80`, ruta `/`, intervalo 10 s, timeout 5 s, unhealthy 3
- Initial delay `300` segundos. Si es muy corto, el grupo recrea las VMs antes de que nginx termine de instalarse.

Antes de seguir, entrar por SSH a una VM y probar `curl localhost`.

![VMs sin IP externa](../../../gcp/01-highly-available-web/images/step-7-vms.png)

![Grupo con autohealing](../../../gcp/01-highly-available-web/images/step-7-mig-autohealing.png)

### 8. Load balancer

Network services > Load balancing > Application Load Balancer, público y global.

- Frontend: HTTP, puerto `80`, IP efímera
- Backend `backend-service-tienda`: grupo `mig-web`, named port `http`, puerto `80`
- Health check `hc-lb`: HTTP, puerto `80`, ruta `/`
- Cloud CDN desmarcado y Cloud Armor en None, para no sumar costos

El estado puede tardar varios minutos en pasar a healthy.

![Load balancer con 2 de 2 healthy](../../../gcp/01-highly-available-web/images/step-8-load-balancer.png)

## Lo mismo por CLI

Se ejecuta en Cloud Shell, bloque por bloque. Si la sesión se cierra, hay que repetir las variables. Son los mismos comandos de `deploy.sh`, probado en Google Cloud.

### Variables y APIs

```bash
export REGION=us-east1
export BUCKET=TU_BUCKET
export PROJECT_ID=$(gcloud config get-value project)
export SA=sa-web@$PROJECT_ID.iam.gserviceaccount.com
gcloud services enable compute.googleapis.com iap.googleapis.com iam.googleapis.com
```

### Red y NAT

```bash
gcloud compute networks create vpc-tienda --subnet-mode=custom
gcloud compute networks subnets create subnet-app --network=vpc-tienda \
  --region=$REGION --range=10.20.0.0/24 --enable-private-ip-google-access
gcloud compute routers create router-tienda --network=vpc-tienda --region=$REGION
gcloud compute routers nats create nat-tienda --router=router-tienda --region=$REGION \
  --auto-allocate-nat-external-ips --nat-all-subnet-ip-ranges
```

### Firewall por CLI

```bash
gcloud compute firewall-rules create allow-iap-ssh --network=vpc-tienda \
  --allow=tcp:22 --source-ranges=35.235.240.0/20 --target-tags=web
gcloud compute firewall-rules create allow-lb --network=vpc-tienda \
  --allow=tcp:80 --source-ranges=130.211.0.0/22,35.191.0.0/16 --target-tags=web
```

### Bucket y permiso

```bash
echo '<h1>TiendaJVS</h1><p>Servidor: SERVIDOR</p>' > index.html
gcloud storage buckets create gs://$BUCKET --location=$REGION \
  --uniform-bucket-level-access --public-access-prevention
gcloud storage cp index.html gs://$BUCKET/
gcloud iam service-accounts create sa-web
gcloud storage buckets add-iam-policy-binding gs://$BUCKET \
  --member="serviceAccount:$SA" --role=roles/storage.objectViewer
```

Si el último comando dice que la cuenta no existe, se espera un minuto y se repite.

### Template y grupo

Primero se guarda el script del paso 6 como `startup.sh`, con el nombre real del bucket.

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

### Balanceador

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

### Borrar todo por CLI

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

## Pruebas

La web se recuperó sola en las dos fallas: una VM borrada y nginx apagado.

Para ver el balanceo en vivo desde Cloud Shell:

```bash
while true; do curl -s -m 3 http://LA_IP | grep Servidor || echo "FALLO"; sleep 1; done
```

| Prueba | Cómo se provoca | Quién lo detecta | Qué pasa |
| --- | --- | --- | --- |
| Muere un servidor | `gcloud compute instances delete NOMBRE --zone=ZONA` | El MIG cuenta 1 de 2 | Crea el reemplazo |
| Muere la aplicación | `sudo systemctl stop nginx` en una VM | Health check de autohealing | Recrea la VM |

La consola no deja borrar una VM administrada por un grupo, por eso la primera prueba va por CLI.

Para confirmar el reemplazo se compara la hora del último arranque. Al recrearse por autohealing, la VM conserva el nombre y también la hora de creación:

```bash
gcloud compute instances list --format="table(name,lastStartTimestamp)"
```

**El LB esquiva, el MIG repara.** El load balancer deja de enviar tráfico a la VM enferma, pero nunca crea VMs.

## Diagnóstico

**Timeout = red. 403 = IAM.** Si hay timeout, no se llega al destino; si hay 403, se llega pero falta permiso.

| Síntoma | Sospechoso | Dónde mirar |
| --- | --- | --- |
| 0 de 2 healthy y `curl localhost` responde | Firewall, tag o health check | Rangos, red y target tag de la regla; tag de la VM; puerto y ruta |
| `curl localhost` da connection refused | nginx no se instaló | Cloud NAT y log del script |
| Sale “Welcome to nginx” | No se copió la página | Nombre del bucket y rol |
| 403 al leer el bucket | IAM | Rol Storage Object Viewer en el bucket |
| SSH no conecta | IAP | Regla de `35.235.240.0/20`, tag y red |
| Las VMs se recrean sin parar | Autohealing | Regla de firewall e initial delay |

Log del script de arranque, dentro de la VM:

```bash
sudo journalctl -u google-startup-scripts --no-pager | tail -30
```

### Caso real de esta práctica

El LB mostró las dos VMs unhealthy con los health checks en TCP. Pasaron a healthy después de cambiarlos a HTTP.

La causa no quedó confirmada. El health check de autohealing también falló en las dos VMs a las 13:01 y a las 13:10, y el grupo recreó al menos una. El problema estaba en las VMs o en el tráfico hacia ellas, no en el LB. HTTP es mejor de todos modos, porque también detecta una página que devuelve error 500.

## Limpieza

Se borra casi al revés de como se creó. Los tres primeros son los que más créditos gastan.

1. Load balancer, con su backend service y `hc-lb`
2. Instance group `mig-web` (el grupo, no las VMs)
3. Cloud NAT y luego el Cloud Router
4. Health check `hc-autohealing`
5. Instance template
6. Reglas de firewall
7. VPC, que borra también la subnet
8. Bucket y service account

Verificación:

```bash
gcloud compute forwarding-rules list
gcloud compute instances list
gcloud compute disks list
gcloud compute addresses list
gcloud compute routers list
gcloud compute health-checks list
gcloud storage ls
```

Los seis primeros deben decir `Listed 0 items`. El último da un error de “matched no objects” cuando no quedan buckets, y es normal.

## Preguntas de repaso

1. Si las VMs no tienen IP pública, ¿por qué el usuario ve la página?
2. ¿Por qué la regla HTTP usa rangos de Google y no la IP del load balancer?
3. ¿Qué diferencia hay entre el health check del LB y el de autohealing?
4. ¿Qué pasa si las VMs nacen antes que el NAT?
5. ¿Por qué el rol va en el bucket y no en el proyecto?
