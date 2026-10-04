#!/bin/bash

set -e

# Create namespaces

for n in host1 host2 tenant1 tenant2; do
ip netns add "$n"
done

# Underlay: host1 <-> host2

ip link add h1-u type veth peer name h2-u
ip link set h1-u netns host1
ip link set h2-u netns host2

ip -n host1 addr add 10.0.0.1/24 dev h1-u
ip -n host2 addr add 10.0.0.2/24 dev h2-u

# Tenant links

ip link add t1-eth netns tenant1 type veth peer name h1-t1 netns host1
ip link add t2-eth netns tenant2 type veth peer name h2-t2 netns host2

ip -n tenant1 link set t1-eth address 02:00:00:00:01:01
ip -n tenant2 link set t2-eth address 02:00:00:00:02:02

ip -n tenant1 addr add 192.168.100.1/24 dev t1-eth
ip -n tenant2 addr add 192.168.100.2/24 dev t2-eth

# Host1 bridge + VXLAN

ip -n host1 link add br0 type bridge
ip -n host1 link add vxlan100 type vxlan id 100 dstport 4789 local 10.0.0.1 dev h1-u nolearning
ip -n host1 link set vxlan100 master br0
ip -n host1 link set h1-t1 master br0

# Host2 bridge + VXLAN

ip -n host2 link add br0 type bridge
ip -n host2 link add vxlan100 type vxlan id 100 dstport 4789 local 10.0.0.2 dev h2-u nolearning
ip -n host2 link set vxlan100 master br0
ip -n host2 link set h2-t2 master br0

# Overlay MTU
for x in "tenant1 t1-eth" "tenant2 t2-eth" \
         "host1 h1-t1" "host2 h2-t2" \
         "host1 br0" "host2 br0" \
         "host1 vxlan100" "host2 vxlan100"; do
    set -- $x
    ip -n "$1" link set "$2" mtu 1450
done

# Bring interfaces up

for n in host1 host2 tenant1 tenant2; do
ip -n "$n" link set lo up
done

ip -n host1 link set h1-u up
ip -n host2 link set h2-u up

ip -n tenant1 link set t1-eth up
ip -n tenant2 link set t2-eth up

ip -n host1 link set h1-t1 up
ip -n host2 link set h2-t2 up

ip -n host1 link set br0 up
ip -n host2 link set br0 up

ip -n host1 link set vxlan100 up
ip -n host2 link set vxlan100 up

# VXLAN FDB

ip netns exec host1 bridge fdb append 
00:00:00:00:00:00 dev vxlan100 dst 10.0.0.2 self permanent

ip netns exec host1 bridge fdb add 
02:00:00:00:02:02 dev vxlan100 dst 10.0.0.2 self permanent

ip netns exec host2 bridge fdb append 
00:00:00:00:00:00 dev vxlan100 dst 10.0.0.1 self permanent

ip netns exec host2 bridge fdb add 
02:00:00:00:01:01 dev vxlan100 dst 10.0.0.1 self permanent

echo "VXLAN lab setup complete."
