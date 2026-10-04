#!/bin/bash
set -e

# 1. Compile the code (O2 optimization is required by the verifier)
clang -O2 -g -target bpf -I/usr/include/$(uname -m)-linux-gnu -c filter.bpf.c -o filter.bpf.o

# 2. Setup the interface hook in host1 namespace
sudo ip netns exec host1 tc qdisc replace dev veth-t1 clsact
sudo ip netns exec host1 tc filter replace dev veth-t1 ingress bpf da obj filter.bpf.o sec tc

# 3. Print the hook status to make sure it actually attached
sudo ip netns exec host1 tc filter show dev veth-t1 ingress

# 4. Push the policy into the map (Blocks 192.168.100.2:8080 using big-endian hex)
sudo ip netns exec host1 bpftool map update name config_map key hex 00 00 00 00 value hex c0 a8 64 02 1f 90 00 00

# 5. Show current map counters
sudo ip netns exec host1 bpftool map dump name stats
