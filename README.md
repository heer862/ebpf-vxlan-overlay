
# Network Namespace and Bridge Implementation Lab

This repository documents the implementation process for isolating network environments using Linux network namespaces (`netns`), virtual Ethernet cables (`veth`),  and software switches (`bridges`).

## 1. Implementation Process

### Part A(Just Basic before task1): Virtual Bridge Switch Environment
To scale the network to three virtual hosts (`a`, `b`, and `c`), we deployed a central Layer 2 bridge switch (`br0`) inside a utility namespace (`sw`).
* Created a software bridge using `ip link add br0 type bridge`.
* Hooked up all virtual host endpoints to the bridge ports using `master br0`.
* Verified the switch ports using `bridge link` and mapped dynamic MAC tracking inside the `bridge fdb show` memory table.

* 
## Task 1 — VXLAN Overlay Network
Built a VXLAN Layer-2 overlay network using Linux network namespaces, veth pairs, Linux bridges, and VXLAN.

The setup contains:

* `host1`, `host2` — VXLAN tunnel endpoints
* `tenant1`, `tenant2` — simulated tenant networks
* `br0` — Linux bridge acting as a virtual switch
* `h1-u`, `h2-u` — underlay link
* `h1-t1`, `h2-t2` — tenant-to-host links
* `vxlan100` — VXLAN interface
* VNI: `100`(this is vxlan network identifier tag)
* VXLAN UDP port: `4789`

## Topology

```text
tenant1                                      tenant2
192.168.100.1                               192.168.100.2
     |                                            |
   t1-eth                                       t2-eth
     |                                            |
   h1-t1                                        h2-t2
     |                                            |
    br0                                          br0
     |                                            |
 vxlan100                                      vxlan100
     |                                            |
    h1-u ====================================== h2-u
 10.0.0.1                                      10.0.0.2

                     UNDERLAY
```

The `10.0.0.x` addresses form the **underlay**, while `192.168.100.x` addresses belong to the **overlay**.

## Implementation

Complete implementation:

[Task 1 implementation script](logs/task1_implementation.sh)

The implementation performs the following steps:

1. Creates `host1`, `host2`, `tenant1`, and `tenant2` network namespaces.
2. Creates a veth pair for the host-to-host underlay.
3. Creates veth pairs connecting each tenant to its host.
4. Assigns tenant IP and MAC addresses.
5. Creates Linux bridges on both hosts.
6. Creates VXLAN interfaces with VNI `100`.
7. Connects the tenant interfaces and VXLAN interfaces to the bridges.
8. Configures an overlay MTU of `1450`.
9. Brings all required interfaces up.
10. Adds static VXLAN FDB entries for the remote tenant MACs.(no learning)

## Key Concepts

### Underlay

The underlay provides IP connectivity between the two Physical endpoints: example:

```text
host1 (10.0.0.1) <=========> host2 (10.0.0.2)
```

### Overlay
It gives isolated endpoints illusion that they are plugged into exact same local switch, ignoring the actual thousands miles of internet btw them.
The tenants communicate using their own virtual network:

```text
tenant1 (192.168.100.1) <=========> tenant2 (192.168.100.2)
```

VXLAN carries the overlay traffic through the underlay.

### VXLAN

The VXLAN interface is configured with:

```text
VNI       = 100
UDP port  = 4789
```

A tenant Ethernet frame is encapsulated inside an outer IP/UDP packet and transported across the underlay.

Conceptually:

```text
Outer packet: 10.0.0.1 → 10.0.0.2
Then comes VXLAN Wrapper -> VNI Tag
Then we have UDP Envelope: 4789
Innermost layer: tenant traffic--> 192.168.100.1 → 192.168.100.2 + Payload
```

### FDB

Static forwarding database entries map the remote tenant MAC address to the remote VXLAN endpoint.

For example:

```text
tenant2 MAC → 10.0.0.2
```

This tells host1 where to send traffic destined for tenant2.

### MTU

The underlay MTU is `1500`, while the overlay MTU is `1450` to account for VXLAN encapsulation overhead.

The maximum IPv4 ICMP payload tested was:

```text
1450 - 20-byte IP header - 8-byte ICMP header = 1422 bytes
```

## Verification

### Tenant-to-tenant ping

```bash
ip netns exec tenant1 ping -c 3 192.168.100.2
```

![Tenant-to-tenant ping](screenshots/task1-vxlan-underlay/ping.png)

### VXLAN packet capture

```bash
ip netns exec host1 tcpdump -ni h1-u udp port 4789
```

This verifies that the tenant traffic is being transported as VXLAN UDP traffic over the underlay.

![VXLAN tcpdump](screenshots/task1-vxlan-underlay/tcpdump.png)

### VXLAN FDB

```bash
ip netns exec host1 bridge fdb show
```

![VXLAN FDB](screenshots/task1-vxlan-underlay/fdb.png)

### MTU verification

Maximum working payload:

```bash
ip netns exec tenant1 ping -M do -s 1422 192.168.100.2
```

Payload exceeding the overlay MTU:

```bash
ip netns exec tenant1 ping -M do -s 1423 192.168.100.2
```

![MTU verification](screenshots/task1-vxlan-underlay/mtu.png)

## Result

The VXLAN overlay was successfully implemented and verified.

The final setup provides:

```text
Underlay:
10.0.0.1 ↔ 10.0.0.2

Overlay:
192.168.100.1 ↔ 192.168.100.2
```

The tenant traffic is encapsulated using VXLAN and transported across the IP underlay.

---

## 📋 2. Shell Logs & Verification
Below are the actual validation logs from the successful communication tests:


