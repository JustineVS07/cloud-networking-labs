# How-to: HA VPN with BGP between Google Cloud and AWS

**English** | [Español](../../es/gcp/02-vpn-multicloud-aws/HOWTO.md)

Each cloud needs data from the other, so the steps go back and forth between consoles.

| | Google Cloud | AWS |
|---|---|---|
| Region | `us-east1` | `us-east-1` |
| Network | Subnet `10.10.0.0/16` | VPC `10.20.0.0/16`, subnet `10.20.1.0/24` |
| ASN | `65020` | `65010` |

## 1. Google Cloud: network and VM

- VPC `gcp-vpc-jvs` in **Custom** mode, with subnet `servers-jvs`
- Firewall, target tag `server-gcp`: TCP 22 from `35.235.240.0/20` (IAP), and TCP 22 and ICMP from `10.20.0.0/16`
- VM with tag `server-gcp` and External IPv4 **None**

![Google Cloud subnet](images/step-1-gcp-subnet.png)
![Google Cloud firewall](images/step-1-gcp-firewall.png)

## 2. AWS: network and EC2

- VPC `aws-vpc-jvs` and subnet `servers-aws-jvs`
- Security group `vm-aws-sg`: ICMP from `10.10.0.0/16` and SSH from `10.20.1.0/24`
- EC2 with Amazon Linux 2023, no key pair and no public IP
- EC2 Instance Connect Endpoint in the same subnet

![AWS subnet](images/step-2-aws-subnet.png)
![AWS security group](images/step-2-aws-security-group.png)

## 3. Google Cloud: HA VPN gateway and Cloud Router

Create both in `us-east1`. The Cloud Router uses ASN `65020`. The gateway returns **two public IPs**, one per interface.

## 4. AWS: customer gateways and virtual private gateway

- One customer gateway per Google Cloud IP. Each accepts a single IP, and its ASN is the **Cloud Router's**: `65020`
- Virtual private gateway with custom ASN `65010`, attached to the VPC

The ASN cannot be edited later on either one.

![Customer gateways](images/step-4-customer-gateways.png)

## 5. AWS: two VPN connections

| Connection | Customer gateway | Routing |
|---|---|---|
| `vpn-gcp-0` | `gcp-cgw-0` (interface 0) | Dynamic (BGP) |
| `vpn-gcp-1` | `gcp-cgw-1` (interface 1) | Dynamic (BGP) |

Leave the network CIDRs and tunnel options empty. Download the configuration as **Generic** with **ikev2**. It holds the pre-shared keys: never publish it.

## 6. AWS: route propagation

Route tables > Route propagation > enable the virtual private gateway. Without it BGP comes up, but the EC2 does not know the way back.

![Propagated route](images/step-6-route-propagation.png)

## 7. Google Cloud: four tunnels and BGP

Create a peer VPN gateway with four interfaces, in this order:

| Peer interface | AWS IP | HA VPN interface |
|---|---|---|
| 0 | `vpn-gcp-0`, tunnel 1 | 0 |
| 1 | `vpn-gcp-0`, tunnel 2 | 0 |
| 2 | `vpn-gcp-1`, tunnel 1 | 1 |
| 3 | `vpn-gcp-1`, tunnel 2 | 1 |

On each tunnel use IKEv2, its own key, peer ASN `65010`, and these addresses from the AWS file:

- **Cloud Router BGP IP:** inside IP of the *customer gateway*
- **BGP peer IP:** inside IP of the *virtual private gateway*

![Four tunnels up on Google Cloud](images/step-7-gcp-tunnels-up.png)
![Tunnels up on AWS](images/step-5-aws-tunnels-up.png)

## 8. Check the learned routes

Cloud Router > Advertised and learned routes. Google Cloud learns `10.20.0.0/16` with AS path `65010`. The lowest MED wins.

![Learned routes](images/step-8-learned-routes.png)

## 9. Failure test

With a ping running on both sides, disable the sessions of one connection from Cloud Shell:

```bash
for n in 1 2; do
  gcloud compute routers update-bgp-peer ROUTER_NAME --region=us-east1 \
    --peer-name=bgp-aws-$n --no-enabled
done
```

To restore them, repeat it with `--enabled`.

## 10. Cleanup

Start with what costs money.

- **Google Cloud:** tunnels, VPN gateway, peer gateway, Cloud Router, VM, firewall rules, VPC
- **AWS:** VPN connections, virtual private gateway (detach, then delete), customer gateways, EC2 (**terminate**, not stop), endpoint, VPC

Delete the downloaded configuration files too.

## Review questions

1. Why does AWS advertise `/16` if the subnet is `/24`?
2. Which ASN goes on the customer gateway, and why?
3. What happens if route propagation is off?
4. Why can traffic leave through one tunnel and return through another?
