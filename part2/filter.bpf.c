#include <linux/bpf.h>

#include <linux/if_ether.h>
#include <linux/ip.h>
#include <linux/tcp.h>
#include <linux/in.h>
#include <linux/pkt_cls.h>
#include <bpf/bpf_helpers.h>
#include <bpf/bpf_endian.h>

struct config {
    __u32 blocked_ip;
    __u16 blocked_port;
    __u16 pad;
};

struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, 1);
    __type(key, __u32);
    __type(value, struct config);
} config_map SEC(".maps");

enum {
    S_TOTAL,
    S_TCP,
    S_DROPPED,
    S_PASSED,
    S_MAX
};

struct {
    __uint(type, BPF_MAP_TYPE_ARRAY);
    __uint(max_entries, S_MAX);
    __type(key, __u32);
    __type(value, __u64);
} stats SEC(".maps");

static __always_inline void bump(__u32 k)
{
    __u64 *v = bpf_map_lookup_elem(&stats, &k);

    if (v)
        __sync_fetch_and_add(v, 1);
}

SEC("tc")
int tenant_filter(struct __sk_buff *skb)
{
    void *data = (void *)(long)skb->data;
    void *end = (void *)(long)skb->data_end;

    bump(S_TOTAL);

    struct ethhdr *eth = data;

    if ((void *)(eth + 1) > end)
        return TC_ACT_OK;

    if (eth->h_proto != bpf_htons(ETH_P_IP))
        return TC_ACT_OK;

    struct iphdr *ip = (void *)(eth + 1);

    if ((void *)(ip + 1) > end)
        return TC_ACT_OK;

    if (ip->protocol != IPPROTO_TCP)
        return TC_ACT_OK;

    if (ip->ihl < 5 || ip->ihl > 15)
        return TC_ACT_OK;

    struct tcphdr *tcp = (void *)ip + ip->ihl * 4;

    if ((void *)(tcp + 1) > end)
        return TC_ACT_OK;

    bump(S_TCP);

    __u32 zero = 0;
    struct config *c = bpf_map_lookup_elem(&config_map, &zero);

    if (!c)
        return TC_ACT_OK;

    if ((c->blocked_ip || c->blocked_port) &&
        (!c->blocked_ip || ip->daddr == c->blocked_ip) &&
        (!c->blocked_port || tcp->dest == c->blocked_port)) {

        bump(S_DROPPED);
        return TC_ACT_SHOT;
    }

    bump(S_PASSED);
    return TC_ACT_OK;
}

char LICENSE[] SEC("license") = "GPL";
