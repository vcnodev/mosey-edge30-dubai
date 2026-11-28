/* radiotest <ifname> <freq_mhz>: monitor-mode RX and TX-injection probe. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <time.h>
#include <poll.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <sys/socket.h>
#include <linux/if_ether.h>
#include <linux/if_packet.h>
#include <linux/netlink.h>
#include <linux/genetlink.h>
#include <linux/nl80211.h>

static void put(struct nlmsghdr *n, int type, const void *d, int len) {
    struct nlattr *a = (struct nlattr *)((char *)n + NLMSG_ALIGN(n->nlmsg_len));
    a->nla_type = type; a->nla_len = NLA_HDRLEN + len;
    memcpy((char *)a + NLA_HDRLEN, d, len);
    n->nlmsg_len = NLMSG_ALIGN(n->nlmsg_len) + NLA_ALIGN(a->nla_len);
}

/* Returns 0 on ACK, negative errno otherwise. *family gets the id on GETFAMILY. */
static int talk(int fd, struct nlmsghdr *n, int *family) {
    char buf[8192];
    if (send(fd, n, n->nlmsg_len, 0) < 0) return -errno;
    for (;;) {
        int len = recv(fd, buf, sizeof buf, 0);
        if (len < 0) return -errno;
        for (struct nlmsghdr *h = (void *)buf; NLMSG_OK(h, len); h = NLMSG_NEXT(h, len)) {
            if (h->nlmsg_type == NLMSG_ERROR)
                return ((struct nlmsgerr *)NLMSG_DATA(h))->error;
            if (!family) continue;
            char *p = (char *)NLMSG_DATA(h) + GENL_HDRLEN, *end = (char *)h + h->nlmsg_len;
            while (p + NLA_HDRLEN <= end) {
                struct nlattr *a = (void *)p;
                if (a->nla_type == CTRL_ATTR_FAMILY_ID) *family = *(unsigned short *)(p + NLA_HDRLEN);
                if (a->nla_len < NLA_HDRLEN) break;
                p += NLA_ALIGN(a->nla_len);
            }
        }
    }
}

static int set_freq(unsigned ifindex, unsigned freq) {
    struct { struct nlmsghdr n; struct genlmsghdr g; char b[128]; } r;
    int fd = socket(AF_NETLINK, SOCK_RAW, NETLINK_GENERIC), fam = 0;
    struct timeval tv = {3, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    memset(&r, 0, sizeof r);
    r.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); r.n.nlmsg_type = GENL_ID_CTRL;
    r.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK; r.g.cmd = CTRL_CMD_GETFAMILY; r.g.version = 1;
    put(&r.n, CTRL_ATTR_FAMILY_NAME, "nl80211", 8);
    talk(fd, &r.n, &fam);
    if (!fam) { close(fd); return -ENOENT; }
    memset(&r, 0, sizeof r);
    r.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); r.n.nlmsg_type = fam;
    r.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK; r.g.cmd = NL80211_CMD_SET_WIPHY;
    put(&r.n, NL80211_ATTR_IFINDEX, &ifindex, 4);
    put(&r.n, NL80211_ATTR_WIPHY_FREQ, &freq, 4);
    int rc = talk(fd, &r.n, NULL);
    close(fd);
    return rc;
}

static long now_ms(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

struct stats { long total, beacons, replies, awdl; };
static unsigned char src[6];

static void listen_for(int fd, int ms, struct stats *s) {
    unsigned char f[4096];
    long end = now_ms() + ms, left;
    while ((left = end - now_ms()) > 0) {
        struct pollfd p = {fd, POLLIN, 0};
        if (poll(&p, 1, left) <= 0) continue;
        int n = recv(fd, f, sizeof f, 0);
        if (n < 8) continue;
        int rt = f[2] | f[3] << 8;
        if (n < rt + 24) continue;
        unsigned char *d = f + rt;
        s->total++;
        if (d[0] == 0x80) s->beacons++;
        if (d[0] == 0x50 && !memcmp(d + 4, src, 6)) s->replies++;
        if (d[0] == 0xd0 && n >= rt + 28 && d[24] == 127 && !memcmp(d + 25, "\x00\x17\xf2", 3)) s->awdl++;
    }
}

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    unsigned ifindex = if_nametoindex(argv[1]);
    int fd = socket(AF_PACKET, SOCK_RAW, htons(ETH_P_ALL));
    struct sockaddr_ll sa = {.sll_family = AF_PACKET, .sll_protocol = htons(ETH_P_ALL), .sll_ifindex = ifindex};
    if (!ifindex || fd < 0 || bind(fd, (void *)&sa, sizeof sa) < 0) { perror("listen"); return 1; }
    struct stats s = {0};
    listen_for(fd, atoi(argv[2]) * 1000, &s);
    printf("frames=%ld awdl=%ld\n", s.total, s.awdl);
    return 0;
}
