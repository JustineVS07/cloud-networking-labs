# Private access on Google Cloud: PGA, PSA and PSC compared

**English** | [Español](../../es/gcp/04-acceso-privado/README.md)

Three ways to reach services without going through the internet. I tested all three, and this page is also my reference for when I need to choose one again.

## In one minute

| Option | In one sentence | I use it to reach |
|---|---|---|
| **PGA**, Private Google Access | A switch on the subnet that lets VMs with no public IP use Google APIs | Cloud Storage, BigQuery, Secret Manager |
| **PSA**, Private services access | A peering between my VPC and Google's services network | Cloud SQL, Memorystore, AlloyDB |
| **PSC**, Private Service Connect | An IP in my own network that leads to a service | Google APIs, or one service from another company |

**How to choose, in order:**

1. Is it a Google API and the VM only lacks a public IP? **PGA**
2. Is it a Google API, but I need a private IP of my own for routes, firewalls or on-premises sites? **PSC for Google APIs**
3. Is it a managed service such as Cloud SQL, used by one VPC, with ranges I control? **PSA**
4. Do the ranges overlap, are there several VPCs, or does the service belong to another company? **PSC for published services**

## What each one is

### PGA: Private Google Access

```
VM with no public IP ──► storage.googleapis.com    yes
VM with no public IP ──► any other website         no
```

- **The problem it solves:** Google APIs have public addresses, so a VM with no public IP and no NAT cannot reach them.
- **How it works:** it is turned on per subnet. The VM keeps using Google's usual addresses, and the traffic stays on Google's network.
- **What to remember:** it is not internet access, and it does not give permissions. The VM still needs an IAM role to read the bucket.

### PSA: Private services access

```
VM or Cloud Run ──► my VPC ══ peering ══ Google's VPC ──► Cloud SQL
                    10.31.1.0/24          10.40.0.0/20
```

- **The problem it solves:** the database runs in a network that belongs to Google, not in mine.
- **How it works:** I reserve a range in my VPC, and a peering joins it to Google's network. Each service takes its IP from that range.
- **Done once per VPC:** the next databases use the same connection.
- **What to remember:**
  - The reserved range must not overlap with any other network, including on-premises sites.
  - It is a peering, so the two networks are joined.
  - For a site that arrives by VPN, two things are needed: the Cloud Router must advertise the reserved range, and the peering must export custom routes. If one is missing, the connection times out.

### PSC: Private Service Connect

```
For Google APIs:          VM ──► 10.60.0.10 ──► Google APIs
For a published service:  VM ──► 10.50.0.100 ──► SNAT ──► load balancer ──► server
```

- **The problem it solves:** using a service without joining the networks, even when both have the same range.
- **How it works:** I create an endpoint, an internal IP that leads to the service. With a published service, the provider sees an address from its own SNAT range and never mine.
- **What to remember:**
  - For **Google APIs** the endpoint IP goes **outside** my subnets, and a private DNS zone sends the usual names to it.
  - For a **published service** the endpoint IP goes **inside** my subnet.
  - It gives access to one service, not to the provider's network.
  - The endpoint for Google APIs does not answer ping. Test it over HTTP.

## Side by side

| | PGA | PSA | PSC |
|---|---|---|---|
| Created on | The subnet | The VPC | The VPC, one endpoint per service |
| IP the client uses | A public Google address | One from the reserved range | An internal one that I choose |
| Joins the networks | No | **Yes** | No |
| Overlapping ranges | Not applicable | Does not work | **Works** |
| Extra charge | None for turning it on | The service, for example Cloud SQL | $0.01 per hour for each endpoint |
| Closest idea in AWS | Gateway endpoint for S3 | No direct equivalent: RDS runs inside your own VPC | PrivateLink |
| Closest idea on a FortiGate | A policy that only allows Google APIs | A link between two sites | A VIP plus an IP pool |

## Names that are easy to confuse

- **Private *Google* Access** is for APIs. **Private *services* access** is for managed services such as Cloud SQL.
- **Private *services* access** joins networks with a peering. **Private *Service* Connect** uses an endpoint and joins nothing.
- Cloud SQL supports both PSA and PSC. With one VPC and no overlap, PSA is enough.

## Architecture of this lab

PGA and PSC were built here. PSA was built in [lab 03](../03-private-database-app/), which has its own diagram.

![Architecture diagram](images/architecture.png)

## Design decisions

- **Private DNS zone for `googleapis.com`:** applications keep using `storage.googleapis.com` and go through the endpoint without any change.
- **The provider publishes one service, not its network:** the client only reaches that web server.
- **Connections accepted by project:** only the projects on the list can connect to the published service.
- **Separate range for the SNAT:** `10.70.0.0/28` hides the client, so the provider never sees an address from its own range.

The full walkthrough is in [HOWTO.md](HOWTO.md).

## Tests performed

**1. Private Google Access.** `000` means no answer. With the setting off, Cloud Storage does not answer. With it on, the VM reads the bucket, and `example.com` is still unreachable: it is not internet access.

![Before and after Private Google Access](images/test-1-private-google-access.png)

**2. Private Service Connect for Google APIs.** The endpoint answers HTTP with a `204`, but not ping, because it does not support ICMP.

![Endpoint answers HTTP but not ping](images/test-2-psc-google-apis.png)

**3. Peering between two networks with the same range.** Google Cloud rejects it.

```
ERROR: (gcloud.compute.networks.peerings.create) Could not fetch resource:
 - An IP range in the peer network (10.50.0.0/24) overlaps with an IP range
   in the local network (10.50.0.0/24)
```

**4. Private Service Connect between the same two networks.** It works. The VM is `10.50.0.2` and the provider sees `10.70.0.2`, an address from the SNAT range. The server replies in Spanish with the source IP it sees.

```
$ hostname -I
10.50.0.2
$ curl http://10.50.0.100
Hola desde el proveedor. Te veo con la IP 10.70.0.2
```

## An unexpected result

The documentation lists Private Google Access as a requirement for VMs with no external IP that use an endpoint for Google APIs. I turned it off to check:

| Destination | PGA off | PGA on |
|---|---|---|
| `199.36.153.8`, a Google address that depends on PGA | `000` | `400` |
| `10.60.0.10`, the endpoint | `204` | `204` |

In my test the endpoint also worked with it off. I keep it on, because that is what Google documents and supports.

## Problem found

| Symptom | Cause | Fix |
|---|---|---|
| The automatic name `storage-<endpoint>.p.googleapis.com` did not resolve after creating the endpoint | The DNS zone existed but was not answering yet | Wait. It resolved later with no changes |

## Cost

About $0.06 per hour with everything running, in January 2027: two small VMs, one internal load balancer and two endpoints. Delete everything the same day.
