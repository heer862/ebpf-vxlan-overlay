# ebpf-vxlan-overlay

# Network Namespace and Bridge Implementation Lab

This repository documents the implementation process for isolating network environments using Linux network namespaces (`netns`), virtual Ethernet cables (`veth`), firewalls (`iptables`), and software switches (`bridges`).

## 🛠️ 1. Implementation Process

### Part A: Direct Cable Namespace Connection
We isolated two environments (`red` and `blue`) and connected them directly using a virtual Ethernet pair.
* Created namespaces using `ip netns add`.
* Cut a virtual cable using `ip link add type veth`.
* Assigned unique IPs on the same `/24` subnet street (`10.1.1.1` and `10.1.1.2`).

### Part B: Virtual Bridge Switch Environment
To scale the network to three virtual hosts (`a`, `b`, and `c`), we deployed a central Layer 2 bridge switch (`br0`) inside a utility namespace (`sw`).
* Created a software bridge using `ip link add br0 type bridge`.
* Hooked up all virtual host endpoints to the bridge ports using `master br0`.
* Verified the switch ports using `bridge link` and mapped dynamic MAC tracking inside the `bridge fdb show` memory table.

---

## 📋 2. Shell Logs & Verification
Below are the actual validation logs from the successful communication tests:


## 📸 4. Screenshots
*(Visual captures of the active topology states are stored inside the `/docs` directory)*


