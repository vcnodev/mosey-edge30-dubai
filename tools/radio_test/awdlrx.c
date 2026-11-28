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


/* awdlrx <ifname> <freq> <seconds>: receive Apple vendor action frames in station mode. */
#include <time.h>
int main(int argc, char **argv) {
    if (argc != 4) return 2;
    unsigned ifindex = if_nametoindex(argv[1]), freq = atoi(argv[2]), dur = 500;
    int fd = socket(AF_NETLINK, SOCK_RAW, NETLINK_GENERIC);
    struct timeval tv = {0, 100000}; setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    struct req r; static char buf[16384]; int fam = 0, n;
    init(&r, GENL_ID_CTRL, CTRL_CMD_GETFAMILY); r.n.nlmsg_flags = NLM_F_REQUEST;
    put(&r.n, CTRL_ATTR_FAMILY_NAME, "nl80211", 8);
    send(fd, &r, r.n.nlmsg_len, 0);
    n = recv(fd, buf, sizeof buf, 0);
    struct nlmsghdr *h = (void *)buf;
    if (n <= 0 || h->nlmsg_type == NLMSG_ERROR) return 1;
    struct nlattr *a = find((char *)NLMSG_DATA(h) + GENL_HDRLEN, h->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN), CTRL_ATTR_FAMILY_ID);
    if (!a) return 1;
    fam = *(unsigned short *)DATA(a);

    unsigned short type = 0x00d0; unsigned char match[] = {0x7f, 0x00, 0x17, 0xf2};
    init(&r, fam, NL80211_CMD_REGISTER_FRAME);
    put(&r.n, NL80211_ATTR_IFINDEX, &ifindex, 4);
    put(&r.n, NL80211_ATTR_FRAME_TYPE, &type, 2);
    put(&r.n, NL80211_ATTR_FRAME_MATCH, match, sizeof match);
    send(fd, &r, r.n.nlmsg_len, 0);
    n = recv(fd, buf, sizeof buf, 0);
    int rc = (n > 0 && h->nlmsg_type == NLMSG_ERROR) ? ((struct nlmsgerr *)NLMSG_DATA(h))->error : -1;
    printf("register: %s\n", rc ? strerror(-rc) : "ok");

    unsigned char srcs[64][6]; int nsrc = 0, frames = 0, roc_ok = 0, roc_err = 0, last_err = 0;
    time_t end = time(NULL) + atoi(argv[3]), next = 0; struct timespec ts; long long nxt = 0;
    while (time(NULL) < end) {
        clock_gettime(CLOCK_MONOTONIC, &ts);
        long long now = ts.tv_sec * 1000LL + ts.tv_nsec / 1000000;
        if (now >= nxt) {
            init(&r, fam, NL80211_CMD_REMAIN_ON_CHANNEL);
            put(&r.n, NL80211_ATTR_IFINDEX, &ifindex, 4);
            put(&r.n, NL80211_ATTR_WIPHY_FREQ, &freq, 4);
            put(&r.n, NL80211_ATTR_DURATION, &dur, 4);
            send(fd, &r, r.n.nlmsg_len, 0);
            nxt = now + 550;
        }
        n = recv(fd, buf, sizeof buf, 0);
        if (n <= 0) continue;
        for (h = (void *)buf; NLMSG_OK(h, n); h = NLMSG_NEXT(h, n)) {
            if (h->nlmsg_type == NLMSG_ERROR) {
                int e = ((struct nlmsgerr *)NLMSG_DATA(h))->error;
                if (e) { roc_err++; last_err = -e; } else roc_ok++;
                continue;
            }
            if (h->nlmsg_type != fam) continue;
            struct genlmsghdr *gh = NLMSG_DATA(h);
            if (gh->cmd != NL80211_CMD_FRAME) continue;
            a = find((char *)gh + GENL_HDRLEN, h->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN), NL80211_ATTR_FRAME);
            if (!a || LEN(a) < 28) continue;
            frames++;
            unsigned char *src = (unsigned char *)DATA(a) + 10;
            int i; for (i = 0; i < nsrc; i++) if (!memcmp(srcs[i], src, 6)) break;
            if (i == nsrc && nsrc < 64) memcpy(srcs[nsrc++], src, 6);
        }
    }
    printf("freq=%u: apple_action_frames=%d distinct_senders=%d (channel requests ok=%d failed=%d %s)\n",
           freq, frames, nsrc, roc_ok, roc_err, roc_err ? strerror(last_err) : "");
    return 0;
}
