# How-to: HA VPN con BGP entre Google Cloud y AWS

[English](../../../gcp/02-multicloud-vpn-aws/HOWTO.md) | **Español**

Cada nube necesita datos de la otra, por eso los pasos van y vienen entre las dos consolas.

| | Google Cloud | AWS |
|---|---|---|
| Región | `us-east1` | `us-east-1` |
| Red | Subnet `10.10.0.0/16` | VPC `10.20.0.0/16`, subnet `10.20.1.0/24` |
| ASN | `65020` | `65010` |

## 1. Google Cloud: red y VM

- VPC `gcp-vpc-jvs` en modo **Custom**, con la subnet `servers-jvs`
- Firewall, target tag `server-gcp`: TCP 22 desde `35.235.240.0/20` (IAP), y TCP 22 e ICMP desde `10.20.0.0/16`
- VM con el tag `server-gcp` y External IPv4 **None**

![Subnet de Google Cloud](../../../gcp/02-multicloud-vpn-aws/images/step-1-gcp-subnet.png)
![Firewall de Google Cloud](../../../gcp/02-multicloud-vpn-aws/images/step-1-gcp-firewall.png)

## 2. AWS: red y EC2

- VPC `aws-vpc-jvs` y subnet `servers-aws-jvs`
- Security group `vm-aws-sg`: ICMP desde `10.10.0.0/16` y SSH desde `10.20.1.0/24`
- EC2 con Amazon Linux 2023, sin key pair y sin IP pública
- EC2 Instance Connect Endpoint en la misma subnet

![Subnet de AWS](../../../gcp/02-multicloud-vpn-aws/images/step-2-aws-subnet.png)
![Security group de AWS](../../../gcp/02-multicloud-vpn-aws/images/step-2-aws-security-group.png)

## 3. Google Cloud: HA VPN gateway y Cloud Router

Los dos en `us-east1`. El Cloud Router usa el ASN `65020`. El gateway entrega **dos IPs públicas**, una por interfaz.

## 4. AWS: customer gateways y virtual private gateway

- Un customer gateway por cada IP de Google Cloud. Cada uno acepta una sola IP, y su ASN es el **del Cloud Router**: `65020`
- Virtual private gateway con ASN propio `65010`, asociado a la VPC

En ninguno de los dos se puede editar el ASN después.

![Customer gateways](../../../gcp/02-multicloud-vpn-aws/images/step-4-customer-gateways.png)

## 5. AWS: dos conexiones VPN

| Conexión | Customer gateway | Enrutamiento |
|---|---|---|
| `vpn-gcp-0` | `gcp-cgw-0` (interfaz 0) | Dynamic (BGP) |
| `vpn-gcp-1` | `gcp-cgw-1` (interfaz 1) | Dynamic (BGP) |

Los CIDR de red y las opciones de túnel se dejan vacíos. La configuración se descarga como **Generic** con **ikev2**. Contiene las claves compartidas: nunca se publica.

## 6. AWS: route propagation

Route tables > Route propagation > activar el virtual private gateway. Sin esto BGP sube, pero la EC2 no conoce el camino de vuelta.

![Ruta propagada](../../../gcp/02-multicloud-vpn-aws/images/step-6-route-propagation.png)

## 7. Google Cloud: cuatro túneles y BGP

Crear un peer VPN gateway con cuatro interfaces, en este orden:

| Interfaz del peer | IP de AWS | Interfaz del HA VPN |
|---|---|---|
| 0 | `vpn-gcp-0`, túnel 1 | 0 |
| 1 | `vpn-gcp-0`, túnel 2 | 0 |
| 2 | `vpn-gcp-1`, túnel 1 | 1 |
| 3 | `vpn-gcp-1`, túnel 2 | 1 |

En cada túnel: IKEv2, su propia clave, peer ASN `65010` y estas direcciones del archivo de AWS:

- **Cloud Router BGP IP:** la inside IP del *customer gateway*
- **BGP peer IP:** la inside IP del *virtual private gateway*

![Cuatro túneles arriba en Google Cloud](../../../gcp/02-multicloud-vpn-aws/images/step-7-gcp-tunnels-up.png)
![Túneles arriba en AWS](../../../gcp/02-multicloud-vpn-aws/images/step-5-aws-tunnels-up.png)

## 8. Revisar las rutas aprendidas

Cloud Router > Advertised and learned routes. Google Cloud aprende `10.20.0.0/16` con AS path `65010`. Gana el MED más bajo.

![Rutas aprendidas](../../../gcp/02-multicloud-vpn-aws/images/step-8-learned-routes.png)

## 9. Prueba de falla

Con un ping corriendo en los dos lados, se desactivan las sesiones de una conexión desde Cloud Shell:

```bash
for n in 1 2; do
  gcloud compute routers update-bgp-peer NOMBRE_ROUTER --region=us-east1 \
    --peer-name=bgp-aws-$n --no-enabled
done
```

Para recuperarlas, se repite con `--enabled`.

## 10. Limpieza

Se empieza por lo que cuesta dinero.

- **Google Cloud:** túneles, VPN gateway, peer gateway, Cloud Router, VM, reglas de firewall, VPC
- **AWS:** conexiones VPN, virtual private gateway (detach y luego delete), customer gateways, EC2 (**terminate**, no stop), endpoint, VPC

También se borran los archivos de configuración descargados.

## Preguntas de repaso

1. ¿Por qué AWS anuncia un `/16` si la subnet es `/24`?
2. ¿Qué ASN lleva el customer gateway, y por qué?
3. ¿Qué pasa si route propagation está apagado?
4. ¿Por qué el tráfico puede salir por un túnel y volver por otro?
