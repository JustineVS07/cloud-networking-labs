# Web privada con alta disponibilidad en Google Cloud

[English](../../../gcp/01-highly-available-web/README.md) | **Español**

Una web pública servida por dos VMs sin IP pública. Sigue funcionando si se cae un servidor o si muere la aplicación.

## Arquitectura

![Diagrama de arquitectura](images/architecture.png)

## Decisiones de diseño

- **VMs sin IP pública:** se entra solo por el load balancer (HTTP) o por IAP (SSH).
- **Mínimo privilegio:** la service account solo puede leer un bucket.
- **Autohealing:** si nginx muere, el grupo reemplaza la VM.
- **Dos health checks:** el del load balancer desvía el tráfico; el de autohealing recrea la VM.

El paso a paso completo, por consola y por CLI, está en [HOWTO.md](HOWTO.md).

## Cómo usarlo

Los scripts están en [`gcp/01-highly-available-web`](../../../gcp/01-highly-available-web/). En Cloud Shell, desde esa carpeta:

```bash
export BUCKET=un-nombre-unico
bash deploy.sh
```

La web puede tardar varios minutos en responder. Los recursos consumen crédito mientras existan. Para borrarlos:

```bash
bash destroy.sh
```

## Pruebas realizadas

La práctica se montó primero desde la consola web y luego se repitió con `deploy.sh`.

El tráfico se reparte entre las dos VMs:

![Peticiones respondidas por las dos VMs](../../../gcp/01-highly-available-web/images/05-balancing.png)

Las dos fallas se provocaron en el montaje por consola:

| Falla provocada | Resultado |
|---|---|
| Borrar una VM | El grupo creó el reemplazo |
| Apagar nginx en una VM | El autohealing la recreó |

![Las dos VMs sanas después de las pruebas](../../../gcp/01-highly-available-web/images/04-recovered.png)

## Problema encontrado

Las dos VMs aparecieron unhealthy al terminar el montaje.

![Backend unhealthy](../../../gcp/01-highly-available-web/images/02-unhealthy.png)

- Revisé la regla de firewall (red, rangos, puerto y tag): estaba correcta.
- Los health checks usaban TCP. Los cambié a HTTP, que también detecta errores de la página.
- Las VMs pasaron a healthy. La causa original no quedó confirmada.

![Regla de firewall](../../../gcp/01-highly-available-web/images/01-firewall.png)
![Health checks en TCP](../../../gcp/01-highly-available-web/images/03-health-checks-tcp.png)

**Aprendizaje:** un timeout apunta a la red; un 403 apunta a permisos.
