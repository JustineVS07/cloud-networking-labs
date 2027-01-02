# Acceso privado en Google Cloud: PGA, PSA y PSC comparados

[English](../../../gcp/04-private-access/README.md) | **Español**

Tres formas de llegar a un servicio sin pasar por internet. Probé las tres, y esta página es también mi referencia para cuando tenga que volver a elegir una.

## En un minuto

| Opción | En una frase | La uso para llegar a |
|---|---|---|
| **PGA**, Private Google Access | Un interruptor de la subnet que deja a las VMs sin IP pública usar las APIs de Google | Cloud Storage, BigQuery, Secret Manager |
| **PSA**, Private services access | Un peering entre mi VPC y la red de servicios de Google | Cloud SQL, Memorystore, AlloyDB |
| **PSC**, Private Service Connect | Una IP de mi propia red que lleva a un servicio | Las APIs de Google, o un servicio de otra empresa |

**Cómo elegir, en orden:**

1. ¿Es una API de Google y a la VM solo le falta IP pública? **PGA**
2. ¿Es una API de Google, pero necesito una IP privada mía para rutas, firewalls o sedes on-premises? **PSC hacia las APIs de Google**
3. ¿Es un servicio administrado como Cloud SQL, lo usa una sola VPC y controlo los rangos? **PSA**
4. ¿Los rangos se solapan, hay varias VPC o el servicio es de otra empresa? **PSC hacia un servicio publicado**

## Qué es cada una

### PGA: Private Google Access

```
VM sin IP pública ──► storage.googleapis.com    sí
VM sin IP pública ──► cualquier otra web        no
```

- **Qué problema resuelve:** las APIs de Google tienen direcciones públicas, así que una VM sin IP pública y sin NAT no llega a ellas.
- **Cómo funciona:** se activa por subnet. La VM sigue usando las direcciones normales de Google, y el tráfico va por la red de Google.
- **Qué recordar:** no es salida a internet, y no da permisos. La VM necesita igualmente un rol de IAM para leer el bucket.

### PSA: Private services access

```
VM o Cloud Run ──► mi VPC ══ peering ══ VPC de Google ──► Cloud SQL
                   10.31.1.0/24         10.40.0.0/20
```

- **Qué problema resuelve:** la base de datos vive en una red de Google, no en la mía.
- **Cómo funciona:** reservo un rango en mi VPC, y un peering la une con la red de Google. Cada servicio toma su IP de ese rango.
- **Se hace una vez por VPC:** las siguientes bases usan la misma conexión.
- **Qué recordar:**
  - El rango reservado no puede solaparse con ninguna otra red, tampoco con las sedes on-premises.
  - Es un peering, así que las dos redes quedan unidas.
  - Para una sede que llega por VPN hacen falta dos cosas: que el Cloud Router anuncie el rango reservado y que el peering exporte las custom routes. Si falta una, da timeout.

### PSC: Private Service Connect

```
Hacia las APIs de Google:     VM ──► 10.60.0.10 ──► APIs de Google
Hacia un servicio publicado:  VM ──► 10.50.0.100 ──► SNAT ──► load balancer ──► servidor
```

- **Qué problema resuelve:** usar un servicio sin unir las redes, aunque las dos tengan el mismo rango.
- **Cómo funciona:** creo un endpoint, una IP interna que lleva al servicio. Con un servicio publicado, el proveedor ve una IP de su propio rango de SNAT y nunca la mía.
- **Qué recordar:**
  - Hacia las **APIs de Google**, la IP del endpoint va **fuera** de mis subnets, y una zona DNS privada le manda los nombres de siempre.
  - Hacia un **servicio publicado**, la IP del endpoint va **dentro** de mi subnet.
  - Da acceso a un servicio, no a la red del proveedor.
  - El endpoint de las APIs de Google no responde al ping. Se prueba por HTTP.

## Lado a lado

| | PGA | PSA | PSC |
|---|---|---|---|
| Se crea en | La subnet | La VPC | La VPC, un endpoint por servicio |
| IP que usa el cliente | Una pública de Google | Una del rango reservado | Una interna que elijo yo |
| Une las redes | No | **Sí** | No |
| Rangos solapados | No aplica | No funciona | **Funciona** |
| Costo extra | Ninguno por activarlo | El servicio, por ejemplo Cloud SQL | $0.01 por hora cada endpoint |
| Lo más parecido en AWS | Gateway endpoint de S3 | Sin equivalente directo: RDS vive dentro de tu propia VPC | PrivateLink |
| Lo más parecido en un FortiGate | Una política que solo permite las APIs de Google | Un enlace entre dos sedes | Un VIP más un IP pool |

## Nombres que se confunden

- **Private *Google* Access** es para APIs. **Private *services* access** es para servicios administrados como Cloud SQL.
- **Private *services* access** une redes con un peering. **Private *Service* Connect** usa un endpoint y no une nada.
- Cloud SQL admite PSA y PSC. Con una sola VPC y sin solapamiento, basta con PSA.

## Arquitectura de esta práctica

Aquí monté PGA y PSC. PSA la monté en la [práctica 03](../03-app-base-de-datos-privada/), que tiene su propio diagrama.

![Diagrama de arquitectura](images/architecture.png)

## Decisiones de diseño

- **Zona DNS privada para `googleapis.com`:** las aplicaciones siguen usando `storage.googleapis.com` y pasan por el endpoint sin ningún cambio.
- **El proveedor publica un servicio, no su red:** el cliente solo llega a ese servidor web.
- **Conexiones aceptadas por proyecto:** solo los proyectos de la lista pueden conectarse al servicio publicado.
- **Un rango aparte para el SNAT:** `10.70.0.0/28` oculta al cliente, así que el proveedor nunca ve una IP de su propio rango.

El paso a paso está en [HOWTO.md](HOWTO.md).

## Pruebas realizadas

**1. Private Google Access.** `000` significa que nadie respondió. Con la opción apagada, Cloud Storage no contesta. Encendida, la VM lee el bucket, y `example.com` sigue sin responder: no es salida a internet.

![Antes y después de Private Google Access](../../../gcp/04-private-access/images/test-1-private-google-access.png)

**2. Private Service Connect hacia las APIs de Google.** El endpoint responde por HTTP con un `204`, pero no al ping, porque no soporta ICMP.

![El endpoint responde HTTP pero no ping](../../../gcp/04-private-access/images/test-2-psc-google-apis.png)

**3. Peering entre dos redes con el mismo rango.** Google Cloud lo rechaza.

```
ERROR: (gcloud.compute.networks.peerings.create) Could not fetch resource:
 - An IP range in the peer network (10.50.0.0/24) overlaps with an IP range
   in the local network (10.50.0.0/24)
```

**4. Private Service Connect entre esas mismas redes.** Funciona. La VM es `10.50.0.2` y el proveedor ve `10.70.0.2`, una IP del rango de SNAT.

```
$ hostname -I
10.50.0.2
$ curl http://10.50.0.100
Hola desde el proveedor. Te veo con la IP 10.70.0.2
```

## Un resultado inesperado

La documentación pone Private Google Access como requisito para las VMs sin IP externa que usan un endpoint hacia las APIs de Google. Lo apagué para comprobarlo:

| Destino | PGA apagado | PGA encendido |
|---|---|---|
| `199.36.153.8`, una dirección de Google que depende de PGA | `000` | `400` |
| `10.60.0.10`, el endpoint | `204` | `204` |

En mi prueba el endpoint también funcionó con PGA apagado. Lo dejo encendido, porque es lo que Google documenta y soporta.

## Problema encontrado

| Síntoma | Causa | Solución |
|---|---|---|
| El nombre automático `storage-<endpoint>.p.googleapis.com` no resolvía después de crear el endpoint | La zona DNS existía, pero aún no respondía | Esperar. Resolvió más tarde sin cambiar nada |

## Costo

Cerca de $0.06 por hora con todo encendido, en enero de 2027: dos VMs pequeñas, un load balancer interno y dos endpoints. Conviene borrar todo el mismo día.
