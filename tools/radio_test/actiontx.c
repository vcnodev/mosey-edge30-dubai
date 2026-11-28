/* actiontx <ifname> <freq> <dest-mac> <category 4|127>: off-channel action frame, report ACK. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <sys/socket.h>
#include <sys/ioctl.h>
#include <net/if.h>
#include <linux/netlink.h>
#include <linux/genetlink.h>
#include <linux/nl80211.h>

static void put(struct nlmsghdr *n, int type, const void *d, int len) {
    struct nlattr *a = (void *)((char *)n + NLMSG_ALIGN(n->nlmsg_len));
    a->nla_type = type; a->nla_len = NLA_HDRLEN + len;
    if (len) memcpy((char *)a + NLA_HDRLEN, d, len);
    n->nlmsg_len = NLMSG_ALIGN(n->nlmsg_len) + NLA_ALIGN(a->nla_len);
}
static struct nlattr *find(void *p, int len, int type) {
    for (char *c = p; len >= NLA_HDRLEN;) {
        struct nlattr *a = (void *)c;
        if (a->nla_len < NLA_HDRLEN || a->nla_len > len) break;
        if ((a->nla_type & NLA_TYPE_MASK) == type) return a;
        c += NLA_ALIGN(a->nla_len); len -= NLA_ALIGN(a->nla_len);
    }
    return NULL;
}
#define DATA(a) ((void *)((char *)(a) + NLA_HDRLEN))
#define LEN(a) ((a)->nla_len - NLA_HDRLEN)
struct req { struct nlmsghdr n; struct genlmsghdr g; char b[512]; };

static void init(struct req *r, int type, int cmd) {
    memset(r, 0, sizeof *r);
    r->n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); r->n.nlmsg_type = type;
    r->n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK; r->g.cmd = cmd; r->g.version = 1;
}

int main(int argc, char **argv) {
    if (argc != 5) return 2;
    unsigned ifindex = if_nametoindex(argv[1]), freq = atoi(argv[2]), dur = 200;
    unsigned char da[6], sa[6];
    if (sscanf(argv[3], "%hhx:%hhx:%hhx:%hhx:%hhx:%hhx", da, da+1, da+2, da+3, da+4, da+5) != 6) return 2;
    int fd = socket(AF_NETLINK, SOCK_RAW, NETLINK_GENERIC);
    struct timeval tv = {2, 0}; setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    struct ifreq ifr = {0}; strncpy(ifr.ifr_name, argv[1], IFNAMSIZ - 1);
    int s = socket(AF_INET, SOCK_DGRAM, 0);
    if (ioctl(s, SIOCGIFHWADDR, &ifr)) { perror("hwaddr"); return 1; }
    memcpy(sa, ifr.ifr_hwaddr.sa_data, 6);

    /* resolve nl80211 and its mlme multicast group */
    struct req r; static char buf[16384]; int fam = 0, grp = 0;
    init(&r, GENL_ID_CTRL, CTRL_CMD_GETFAMILY); r.n.nlmsg_flags = NLM_F_REQUEST;
    put(&r.n, CTRL_ATTR_FAMILY_NAME, "nl80211", 8);
    send(fd, &r, r.n.nlmsg_len, 0);
    int n = recv(fd, buf, sizeof buf, 0);
    struct nlmsghdr *h = (void *)buf;
    if (n <= 0 || h->nlmsg_type == NLMSG_ERROR) return 1;
    char *at = (char *)NLMSG_DATA(h) + GENL_HDRLEN; int al = h->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
    struct nlattr *a = find(at, al, CTRL_ATTR_FAMILY_ID); if (!a) return 1; fam = *(unsigned short *)DATA(a);
    struct nlattr *g = find(at, al, CTRL_ATTR_MCAST_GROUPS);
    if (g) for (char *c = DATA(g); c < (char *)g + g->nla_len; c += NLA_ALIGN(((struct nlattr *)c)->nla_len)) {
        struct nlattr *e = (void *)c;
        struct nlattr *nm = find(DATA(e), LEN(e), CTRL_ATTR_MCAST_GRP_NAME), *id = find(DATA(e), LEN(e), CTRL_ATTR_MCAST_GRP_ID);
        if (nm && id && !strcmp(DATA(nm), "mlme")) grp = *(int *)DATA(id);
        if (!e->nla_len) break;
    }
    setsockopt(fd, SOL_NETLINK, NETLINK_ADD_MEMBERSHIP, &grp, sizeof grp);

    unsigned char f[64] = {0xd0, 0};
    memcpy(f + 4, da, 6); memcpy(f + 10, sa, 6); memcpy(f + 16, da, 6);
    int fl = 24;
    if (atoi(argv[4]) == 127) { unsigned char v[] = {127, 0x00, 0x17, 0xf2, 8, 0x10, 3, 0, 0, 0, 0, 0, 0}; memcpy(f + fl, v, sizeof v); fl += sizeof v; }
    else { unsigned char v[] = {4, 9, 0x00, 0x17, 0xf2, 0, 0, 0, 0}; memcpy(f + fl, v, sizeof v); fl += sizeof v; }

    int acked = 0, unacked = 0, refused = 0, nostatus = 0, err = 0;
    for (int i = 0; i < 10; i++) {
        init(&r, fam, NL80211_CMD_FRAME);
        put(&r.n, NL80211_ATTR_IFINDEX, &ifindex, 4);
        put(&r.n, NL80211_ATTR_WIPHY_FREQ, &freq, 4);
        put(&r.n, NL80211_ATTR_OFFCHANNEL_TX_OK, NULL, 0);
        put(&r.n, NL80211_ATTR_DURATION, &dur, 4);
        put(&r.n, NL80211_ATTR_FRAME, f, fl);
        send(fd, &r, r.n.nlmsg_len, 0);
        unsigned long long cookie = 0; int done = 0;
        while (!done && (n = recv(fd, buf, sizeof buf, 0)) > 0)
            for (h = (void *)buf; NLMSG_OK(h, n); h = NLMSG_NEXT(h, n)) {
                if (h->nlmsg_type == NLMSG_ERROR) {
                    int e = ((struct nlmsgerr *)NLMSG_DATA(h))->error;
                    if (e) { refused++; err = -e; done = 1; }
                    continue;
                }
                if (h->nlmsg_type != fam) continue;
                struct genlmsghdr *gh = NLMSG_DATA(h);
                at = (char *)gh + GENL_HDRLEN; al = h->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
                a = find(at, al, NL80211_ATTR_COOKIE);
                if (gh->cmd == NL80211_CMD_FRAME && a) cookie = *(unsigned long long *)DATA(a);
                if (gh->cmd == NL80211_CMD_FRAME_TX_STATUS && a && *(unsigned long long *)DATA(a) == cookie) {
                    if (find(at, al, NL80211_ATTR_ACK)) acked++; else unacked++;
                    done = 1;
                }
            }
        if (!done) nostatus++;
        usleep(300000);
    }
    printf("freq=%u category=%s: acked=%d not_acked=%d refused=%d(%s) no_status=%d\n",
           freq, argv[4], acked, unacked, refused, refused ? strerror(err) : "-", nostatus);
    return 0;
}
