# Private, highly available website on Google Cloud

**English** | [Español](../../es/gcp/01-web-alta-disponibilidad/README.md)

A public website served by two VMs with no public IP. It keeps working if a server goes down or the application dies.

## Architecture

![Architecture diagram](images/architecture.png)

## Design decisions

- **VMs with no public IP:** the only ways in are the load balancer (HTTP) and IAP (SSH).
- **Least privilege:** the service account can only read one bucket.
- **Autohealing:** if nginx dies, the group replaces the VM.
- **Two health checks:** the load balancer one steers traffic away; the autohealing one recreates the VM.

The full walkthrough, with console and CLI steps, is in [HOWTO.md](HOWTO.md).

## Usage

In Cloud Shell, from this folder:

```bash
export BUCKET=a-unique-name
bash deploy.sh
```

The site can take several minutes to respond. Resources consume credit while they exist. To delete them:

```bash
bash destroy.sh
```

## Tests performed

The lab was first built from the web console, then rebuilt with `deploy.sh`.

Traffic is shared between both VMs:

![Requests answered by both VMs](images/05-balancing.png)

Both failures were triggered on the console build:

| Failure triggered | Result |
|---|---|
| Delete a VM | The group created the replacement |
| Stop nginx on a VM | Autohealing recreated it |

![Both VMs healthy after the tests](images/04-recovered.png)

## Problem found

Both VMs showed up as unhealthy right after the build.

![Unhealthy backend](images/02-unhealthy.png)

- I checked the firewall rule (network, ranges, port and tag): it was correct.
- The health checks used TCP. I switched them to HTTP, which also catches page errors.
- The VMs turned healthy. The original cause was not confirmed.

![Firewall rule](images/01-firewall.png)
![TCP health checks](images/03-health-checks-tcp.png)

**Takeaway:** a timeout points to the network; a 403 points to permissions.
