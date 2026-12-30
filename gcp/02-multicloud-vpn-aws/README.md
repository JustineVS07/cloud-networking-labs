# Multicloud network: Google Cloud and AWS over HA VPN

**English** | [Español](../../es/gcp/02-vpn-multicloud-aws/README.md)

Two private networks, one on each cloud, connected with four IPsec tunnels and BGP. Traffic keeps flowing when half of the connection goes down.

## Architecture

![Architecture diagram](images/architecture.png)

## Design decisions

- **Four tunnels:** two AWS VPN connections, one per HA VPN interface. This is the topology Google requires for its 99.99% SLA against AWS.
- **BGP instead of static routes:** each cloud learns the other's network and drops the paths that fail.
- **No public IPs on the machines:** SSH goes through IAP on Google Cloud and EC2 Instance Connect Endpoint on AWS.
- **Non-overlapping ranges:** `10.10.0.0/16` on Google Cloud and `10.20.0.0/16` on AWS.

The full console walkthrough is in [HOWTO.md](HOWTO.md).

## Tests performed

**1. Private connectivity in both directions.** 0% packet loss and about 14 ms.

![Ping from Google Cloud to AWS](images/test-1-ping-gcp-to-aws.png)
![Ping from AWS to Google Cloud](images/test-1-ping-aws-to-gcp.png)

**2. Half of the connection down.** I disabled the two BGP sessions of the first VPN connection with a ping running on each side.

![Two BGP sessions down](images/test-2-two-sessions-down.png)
![Ping continues without gaps](images/test-2-traffic-continues.png)

The captured output shows no missing packets. Latency moved from 13.9 to 14.2 ms, which is consistent with a change of path. This was a controlled shutdown: an abrupt failure would lose packets until BGP detects it.

## Problems found

| Symptom | Cause | Fix |
|---|---|---|
| SSH to the Google Cloud VM timed out | No firewall rule for the IAP range | Allow TCP 22 from `35.235.240.0/20` |
| AWS subnet created as `10.20.0.0/16` | `/16` mask instead of `/24`, so AWS normalized it to the whole VPC | Recreate it as `10.20.1.0/24` |
| EC2 launch rejected by the security group | The name started with `sg-`, a prefix reserved by AWS | Rename it to `vm-aws-sg` |
| Tunnels `Down` on AWS but up on Google Cloud | AWS had IPsec up and was still registering BGP | Wait and refresh |

**Takeaway:** AWS advertises the whole VPC range, while Google Cloud advertises each subnet, because a Google Cloud VPC has no range of its own.

## Cost

About $0.32 per hour while the VPN exists, at December 2026 list prices: four tunnels on Google Cloud, plus two VPN connections and four public IPs on AWS. Delete everything the same day.
