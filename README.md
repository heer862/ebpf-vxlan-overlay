
# wecrecsssss

This repository documents the implementation process for isolating network environments using Linux network namespaces (`netns`), virtual Ethernet cables (`veth`),  and software switches (`bridges`).


### Task 0(Just Basics before task1): Virtual Bridge Switch Environment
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


[Working Flowchart of TASK 1](screenshots/task1-vxlan-underlay/flowchart.png)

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
## TASK 2:
# eBPF TCP Tenant Filter with TC

An eBPF-based packet filtering implementation using the **Linux Traffic Control (TC)** subsystem.

The project attaches an eBPF program to the **`h1-t1` interface (`veth-t1`) inside the `host1` network namespace**. The program inspects Ethernet, IPv4, and TCP headers, maintains packet statistics using BPF maps, and dynamically blocks traffic matching a configured **destination IP address and TCP destination port**.

The implementation demonstrates:

* eBPF program compilation and loading
* TC ingress attachment
* Packet inspection using eBPF
* BPF ARRAY maps for configuration and statistics
* Dynamic filtering policy
* Packet counters
* Successful connectivity for allowed traffic
* Dropped connectivity for blocked traffic

---

### Attachment point

The eBPF program is attached specifically at:

```text
host1 namespace --> h1-t1 --> ingress TC hook --> filter.bpf.o --> tenant_filter()
```

This means packets entering `host1` through `h1-t1` are inspected by the eBPF program.

---

# 2. Files

### `filter.bpf.c`

Contains the eBPF packet-filtering program.

### `filter.bpf.o`

Compiled eBPF object (using clang) loaded by the TC subsystem.

---

# 3. eBPF Program Overview

The main function is:

```c
SEC("tc")
int tenant_filter(struct __sk_buff *skb)
```

The program follows this processing pipeline:
[flow of questions asked](part2/Tenant Network Connectivity-2026-10-04-230907.png)
---

# 4. Packet Statistics

The program maintains four counters using a BPF ARRAY map.

```c
enum {S_TOTAL,S_TCP,S_DROPPED,S_PASSED,S_MAX };
```

The counters represent:

| Counter     | Meaning                                    |
| ----------- | ------------------------------------------ |
| `S_TOTAL`   | Total packets observed by the eBPF program |
| `S_TCP`     | IPv4 TCP packets inspected                 |
| `S_DROPPED` | Packets dropped by the filtering policy    |
| `S_PASSED`  | Packets allowed through                    |

The counters are stored in:

```c
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, S_MAX);
    __type(key, __u32);
    __type(value, __u64);
} stats SEC(".maps");
```

The helper function:

```c
static __always_inline void bump(__u32 k)
{
    __u64 *v = bpf_map_lookup_elem(&stats, &k);

    if (v)
        __sync_fetch_and_add(v, 1);
}
```

looks up the corresponding counter and atomically increments it.

This allows packet statistics to be collected directly inside the kernel without maintaining userspace state.

---

# 5. Dynamic Filtering Configuration

The filtering policy is stored in another BPF ARRAY map:

```c
struct config {
    __u32 blocked_ip;
    __u16 blocked_port;
    __u16 pad;
};
```

The map is defined as:

```c
struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, 1);
    __type(key, __u32);
    __type(value, struct config);
} config_map SEC(".maps");
```

The map contains a single configuration entry at key `0`.

The policy supports:

```text
blocked_ip
blocked_port
```

A packet is dropped when its destination matches the configured policy.

---

# 6. Packet Parsing

The program obtains packet boundaries from the `__sk_buff` structure:

```c
void *data = (void *)(long)skb->data;
void *end = (void *)(long)skb->data_end;
```

Every header access is bounds-checked before dereferencing it.(**EBPF VERIFIER**)

### Ethernet validation

```c
struct ethhdr *eth = data;

if ((void *)(eth + 1) > end)
    return TC_ACT_OK;
```

The program then checks whether the packet contains IPv4:

```c
if (eth->h_proto != bpf_htons(ETH_P_IP))
    return TC_ACT_OK;
```

Non-IPv4 packets are allowed through.

### IPv4 validation

```c
struct iphdr *ip = (void *)(eth + 1);

if ((void *)(ip + 1) > end)
    return TC_ACT_OK;
```

The protocol field is checked:

```c
if (ip->protocol != IPPROTO_TCP)
    return TC_ACT_OK;
```

Therefore, only TCP packets continue to the filtering stage.

### TCP header

The IPv4 header length is used to locate the TCP header:

```c
if (ip->ihl < 5 || ip->ihl > 15)
    return TC_ACT_OK;

struct tcphdr *tcp = (void *)ip + ip->ihl * 4;
```

The TCP header is then bounds-checked:

```c
if ((void *)(tcp + 1) > end)
    return TC_ACT_OK;
```

---

# 7. Filtering Logic

The configuration is retrieved from the BPF map:

```c
__u32 zero = 0;
struct config *c = bpf_map_lookup_elem(&config_map, &zero);
```

The filtering condition is:

```c
if ((c->blocked_ip || c->blocked_port) &&
    (!c->blocked_ip || ip->daddr == c->blocked_ip) &&
    (!c->blocked_port || tcp->dest == c->blocked_port)) {
```

This allows either field to act as a wildcard.

For example:

| Configuration | Effect                                  |
| ------------- | --------------------------------------- |
| IP + port     | Block only that destination IP and port |
| IP only       | Block traffic to that IP                |
| Port only     | Block TCP traffic to that port          |
| Neither       | No filtering                            |

When the packet matches:

```c
bump(S_DROPPED);
return TC_ACT_SHOT;
```

`TC_ACT_SHOT` causes the packet to be dropped.

Otherwise:

```c
bump(S_PASSED);
return TC_ACT_OK;
```

allows the packet to continue normally.

---

# 8. Compilation

The eBPF program is compiled using Clang with BPF target support.

```bash
clang -O2 -g -target bpf \-I/usr/include/$(uname -m)-linux-gnu \ -c filter.bpf.c \ -o filter.bpf.o
```
                                  
The resulting object file is:

```text
filter.bpf.o
```

---

# 9. Creating the TC Hook
{A qdisc (Queuing Discipline) is the traffic manager inside the Linux kernel that controls how network packets are queued, delayed, shaped, or dropped on a network interface
clsact is a special, non-queueing qdisc. It was invented just to give tools (like eBPF or simple filters) a high-speed checkpoint to look at incoming and outgoing packets without messing with actual packet queues or causing delays.}
The TC `clsact` qdisc is installed on `h1-t1` inside `host1`:

```bash
sudo ip netns exec host1 \
    tc qdisc replace dev h1-t1 clsact
```

This creates the ingress/egress TC hook infrastructure.

The eBPF program is then attached to the ingress hook:

```bash
sudo ip netns exec host1 \
    tc filter replace dev veth-t1 ingress bpf da \
    obj filter.bpf.o sec tc
```

### Important

The attachment is:

```text
Namespace : host1
Interface : veth-t1
Hook      : ingress
Program   : tenant_filter()
Section   : tc
```

---

# 10. Verifying the Attachment

The attached filter can be verified using:

```bash
sudo ip netns exec host1 \
    tc filter show dev h1-t1 ingress
```
[output on terminal](task2-ebpf/Screenshot from 2026-10-05 02-04-08)

This output means that an eBPF program firewall named tenant_filter is successfully attached to the incoming (ingress) path of your network interface and is currently active

# 11. Loading the Filtering Policy

The policy is pushed into `config_map` using `bpftool`.

The configured policy blocks:

```text
Destination IP   : 192.168.100.2
Destination Port : 8080
```

The map is updated using:

```bash
sudo ip netns exec host1 \
    bpftool map update name config_map \
    key hex 00 00 00 00 \
    value hex c0 a8 64 02 1f 90 00 00
```

### Policy encoding

The IP address:

```text
192.168.100.2
```

is represented as:

```text
c0 a8 64 02
```

The TCP port:

```text
8080
```

is:

```text
0x1f90
```

Therefore the configuration value is:

```text
c0 a8 64 02 1f 90 00 00
```

The final two bytes are padding corresponding to:

```c
__u16 pad;
```

---

# 12. Packet Statistics

The statistics map can be inspected using:

```bash
sudo ip netns exec host1 \
    bpftool map dump name stats
```

The counters are updated whenever packets traverse the eBPF program.

Conceptually:

```text
S_TOTAL    -> packets seen
S_TCP      -> IPv4 TCP packets
S_DROPPED  -> packets matching policy
S_PASSED   -> packets allowed
```

**Screenshot — Initial statistics**

> Add screenshot showing the statistics map before generating test traffic.

Suggested filename:

```text
screenshots/02-initial-stats.png
```

---

# 13. Connectivity Demonstration

The implementation should be demonstrated with two connectivity cases:

### Case 1 — Allowed traffic

Generate TCP traffic that does **not** match the configured filtering policy.

Expected result:

```text
Connection succeeds
        |
        v
S_PASSED increases
```

### Case 2 — Blocked traffic

Generate TCP traffic destined for:

```text
192.168.100.2:8080
```

Expected result:

```text
Connection fails / packet is dropped
             |
             v
       S_DROPPED increases
```

This demonstrates that the eBPF program is actively processing packets rather than merely being attached to the interface.

---

# 14. Demonstrating the Allowed Case

Run the connectivity test for an allowed destination/port.

Example:

```bash
# Example only — use the connectivity command appropriate
# to your topology/application.
```

Record the result in the terminal.

Expected observation:

```text
Connection successful
```

Then inspect the statistics:

```bash
sudo ip netns exec host1 \
    bpftool map dump name stats
```

The important observation is that:

```text
S_TOTAL
S_TCP
S_PASSED
```

increase appropriately, while the blocked counter does not increase for the allowed traffic.

**Screenshot — Allowed connectivity**

> Add the terminal screenshot showing:
>
> 1. The successful connectivity test
> 2. The corresponding `bpftool map dump name stats` output

Suggested filename:

```text
screenshots/03-allowed-traffic.png
```

---

# 15. Demonstrating the Blocked Case

The configured policy is:

```text
192.168.100.2:8080
```

Generate TCP traffic towards this destination.

The eBPF program reaches:

```c
bump(S_DROPPED);
return TC_ACT_SHOT;
```

Therefore the packet is discarded at the TC ingress hook.

Expected result:

```text
Connection attempt
       |
       v
veth-t1 ingress
       |
       v
tenant_filter()
       |
       v
Destination = 192.168.100.2:8080
       |
       v
POLICY MATCH
       |
       v
TC_ACT_SHOT
       |
       v
PACKET DROPPED
```

**Screenshot — Blocked connectivity**

> Add the terminal screenshot showing the failed/blocked connectivity attempt.

Suggested filename:

```text
screenshots/04-blocked-traffic.png
```

---

# 16. Verifying the Drop Counter

After generating blocked traffic:

```bash
sudo ip netns exec host1 \
    bpftool map dump name stats
```

The important change should be an increase in:

```text
S_DROPPED
```

For example, the demonstration should show a progression conceptually similar to:

```text
Before blocked traffic:

S_TOTAL    = X
S_TCP      = Y
S_DROPPED  = 0
S_PASSED   = Z
```

After blocked traffic:

```text
S_TOTAL    = X + N
S_TCP      = Y + N
S_DROPPED  = N
S_PASSED   = Z
```

The exact numbers depend on the number of packets generated by the connectivity test.

**Screenshot — Statistics after filtering**

> Add the final `bpftool map dump name stats` output here.

Suggested filename:

```text
screenshots/05-final-stats.png
```

---





## 📋 2. Shell Logs & Verification
Below are the actual validation logs from the successful communication tests:


