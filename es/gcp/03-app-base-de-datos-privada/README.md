# App pública con base de datos privada: Cloud Run y Cloud SQL

[English](../../../gcp/03-private-database-app/README.md) | **Español**

Un libro de visitas que cualquiera puede abrir desde internet, con una base PostgreSQL sin IP pública.

Esta práctica trata de la infraestructura. La [app](../../../gcp/03-private-database-app/app/) es un programa pequeño en Python que solo sirve para usarla.

## Arquitectura

![Diagrama de arquitectura](images/architecture.png)

## Decisiones de diseño

- **Private services access en vez de Private Service Connect:** una sola VPC usa la base, así que basta con un peering.
- **Rango reservado elegido a mano:** `10.40.0.0/20`, en vez de dejar que Google escoja. En una empresa no debe chocar con las redes on-premises.
- **Red en Terraform, antes de que exista la base:** el [código](../../../gcp/03-private-database-app/terraform/) crea la VPC, la subnet, el rango y el peering.
- **Contraseña en Secret Manager:** no está en el código, ni en la imagen, ni en la configuración visible.
- **Una identidad para la app:** su service account no tiene roles en el proyecto. Solo puede leer ese secreto.

El paso a paso está en [HOWTO.md](HOWTO.md).

## Pruebas realizadas

**1. La app llega a la base.** El mensaje se guarda por el camino privado.

![Mensaje guardado](../../../gcp/03-private-database-app/images/test-1-message.png)

**2. Canary.** La versión 2 recibe el 50% de las visitas. Muestra el mensaje escrito en la versión 1, porque las dos usan la misma base.

![Tráfico repartido](../../../gcp/03-private-database-app/images/test-2-canary.png)
![Versión 2 con el mismo mensaje](../../../gcp/03-private-database-app/images/test-2-version-2.png)

**3. Rollback.** Todo el tráfico vuelve a la versión 1, sin construir nada.

![Todo el tráfico en la versión 1](../../../gcp/03-private-database-app/images/test-3-rollback.png)
![De nuevo la versión 1](../../../gcp/03-private-database-app/images/test-3-version-1.png)

El rollback recupera la app, no los datos. Para los datos hacen falta backups.

## Problema encontrado

| Síntoma | Causa | Solución |
|---|---|---|
| `terraform apply` creó tres recursos y falló en el peering con un 403 | La API Cloud Resource Manager estaba apagada | Activarla y repetir el apply: Terraform solo creó lo que faltaba |

## Qué cambiaría para producción

- Alta disponibilidad, backups con point-in-time recovery y deletion protection en Cloud SQL
- Load balancer con Cloud Armor delante de Cloud Run
- Un usuario de base de datos limitado a su tabla, o autenticación con IAM
- Reglas de firewall de salida, porque cualquier máquina de esta VPC tiene ruta hacia la base
- Escaneo de vulnerabilidades en las imágenes

## Costo

Cerca de $0.01 por hora por la instancia más pequeña de Cloud SQL, en enero de 2027. Cobra mientras exista, aunque no haya visitas. Conviene borrarla el mismo día.
