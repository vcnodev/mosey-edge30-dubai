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


/* monif add|del <name>: create or remove a monitor interface next to wlan0 */
int main(int argc, char **argv) {
    if (argc != 3) return 2;
    struct { struct nlmsghdr n; struct genlmsghdr g; char b[128]; } r;
    int fd = socket(AF_NETLINK, SOCK_RAW, NETLINK_GENERIC), fam = 0;
    struct timeval tv = {3, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    memset(&r, 0, sizeof r);
    r.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); r.n.nlmsg_type = GENL_ID_CTRL;
    r.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK; r.g.cmd = CTRL_CMD_GETFAMILY; r.g.version = 1;
    put(&r.n, CTRL_ATTR_FAMILY_NAME, "nl80211", 8);
    talk(fd, &r.n, &fam);
    if (!fam) return 1;
    int add = !strcmp(argv[1], "add");
    unsigned idx = if_nametoindex(add ? "wlan0" : argv[2]), type = NL80211_IFTYPE_MONITOR;
    memset(&r, 0, sizeof r);
    r.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); r.n.nlmsg_type = fam;
    r.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK;
    r.g.cmd = add ? NL80211_CMD_NEW_INTERFACE : NL80211_CMD_DEL_INTERFACE;
    put(&r.n, NL80211_ATTR_IFINDEX, &idx, 4);
    if (add) {
        put(&r.n, NL80211_ATTR_IFNAME, argv[2], strlen(argv[2]) + 1);
        put(&r.n, NL80211_ATTR_IFTYPE, &type, 4);
    }
    int rc = talk(fd, &r.n, NULL);
    printf("monif %s %s: %s\n", argv[1], argv[2], rc ? strerror(-rc) : "ok");
    return !!rc;
}
