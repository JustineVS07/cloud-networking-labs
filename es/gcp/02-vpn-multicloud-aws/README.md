# Red multicloud: Google Cloud y AWS por HA VPN

[English](../../../gcp/02-multicloud-vpn-aws/README.md) | **Español**

Dos redes privadas, una en cada nube, conectadas con cuatro túneles IPsec y BGP. El tráfico sigue pasando cuando se cae la mitad de la conexión.

## Arquitectura

![Diagrama de arquitectura](images/architecture.png)

## Decisiones de diseño

- **Cuatro túneles:** dos conexiones VPN de AWS, una por cada interfaz del HA VPN. Es la topología que Google exige para su SLA de 99.99% contra AWS.
- **BGP en vez de rutas estáticas:** cada nube aprende la red de la otra y descarta los caminos que fallan.
- **Máquinas sin IP pública:** el SSH pasa por IAP en Google Cloud y por EC2 Instance Connect Endpoint en AWS.
- **Rangos que no se solapan:** `10.10.0.0/16` en Google Cloud y `10.20.0.0/16` en AWS.

El paso a paso por consola está en [HOWTO.md](HOWTO.md).

## Pruebas realizadas

**1. Conectividad privada en los dos sentidos.** 0% de pérdida y unos 14 ms.

![Ping de Google Cloud a AWS](../../../gcp/02-multicloud-vpn-aws/images/test-1-ping-gcp-to-aws.png)
![Ping de AWS a Google Cloud](../../../gcp/02-multicloud-vpn-aws/images/test-1-ping-aws-to-gcp.png)

**2. La mitad de la conexión caída.** Desactivé las dos sesiones BGP de la primera conexión VPN, con un ping corriendo en cada lado.

![Dos sesiones BGP caídas](../../../gcp/02-multicloud-vpn-aws/images/test-2-two-sessions-down.png)
![El ping continúa sin saltos](../../../gcp/02-multicloud-vpn-aws/images/test-2-traffic-continues.png)

En la salida capturada no falta ningún paquete. La latencia pasó de 13.9 a 14.2 ms, lo que concuerda con un cambio de camino. Fue un apagado controlado: una caída brusca perdería paquetes hasta que BGP la detecte.

## Problemas encontrados

| Síntoma | Causa | Solución |
|---|---|---|
| El SSH a la VM de Google Cloud daba timeout | Faltaba la regla de firewall para el rango de IAP | Permitir TCP 22 desde `35.235.240.0/20` |
| La subnet de AWS se creaba como `10.20.0.0/16` | Máscara `/16` en vez de `/24`: AWS la ajustó a toda la VPC | Recrearla como `10.20.1.0/24` |
| La EC2 no se creaba por el security group | El nombre empezaba con `sg-`, un prefijo reservado por AWS | Llamarlo `vm-aws-sg` |
| Túneles `Down` en AWS pero arriba en Google Cloud | AWS tenía IPsec arriba y aún estaba registrando BGP | Esperar y refrescar |

**Aprendizaje:** AWS anuncia el rango completo de la VPC, y Google Cloud anuncia cada subnet, porque su VPC no tiene rango propio.

## Costo

Unos $0.32 por hora mientras exista la VPN, a precios de lista de diciembre de 2026: cuatro túneles en Google Cloud, más dos conexiones VPN y cuatro IPs públicas en AWS. Conviene borrar todo el mismo día.
