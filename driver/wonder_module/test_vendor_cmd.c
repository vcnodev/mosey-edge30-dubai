#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <net/if.h>
#include <linux/netlink.h>
#include <linux/genetlink.h>
#include <linux/nl80211.h>
#include <errno.h>

#define WONDER_VENDOR_ID 0x001A11
#define WONDER_SUBCMD_GET_MAC_ADDR 5

struct nl_req {
    struct nlmsghdr n;
    struct genlmsghdr g;
    char buf[256];
};

static int get_family_id(int fd, const char *family_name) {
    struct {
        struct nlmsghdr n;
        struct genlmsghdr g;
        char buf[128];
    } req;
    char recvbuf[1024];

    memset(&req, 0, sizeof(req));
    req.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN);
    req.n.nlmsg_flags = NLM_F_REQUEST;
    req.n.nlmsg_type = GENL_ID_CTRL;
    req.g.cmd = CTRL_CMD_GETFAMILY;
    req.g.version = 1;

    // Add CTRL_ATTR_FAMILY_NAME
    int len = strlen(family_name) + 1;
    struct nlattr *nla = (struct nlattr *)((char *)&req + NLMSG_ALIGN(req.n.nlmsg_len));
    nla->nla_type = CTRL_ATTR_FAMILY_NAME;
    nla->nla_len = NLA_HDRLEN + len;
    memcpy((char *)nla + NLA_HDRLEN, family_name, len);
    req.n.nlmsg_len = NLMSG_ALIGN(req.n.nlmsg_len) + NLA_ALIGN(nla->nla_len);

    if (send(fd, &req, req.n.nlmsg_len, 0) < 0) {
        perror("send GETFAMILY");
        return -1;
    }

    int ret = recv(fd, recvbuf, sizeof(recvbuf), 0);
    if (ret < 0) {
        perror("recv GETFAMILY");
        return -1;
    }

    struct nlmsghdr *nh = (struct nlmsghdr *)recvbuf;
    if (!NLMSG_OK(nh, ret) || nh->nlmsg_type == NLMSG_ERROR) {
        fprintf(stderr, "Invalid GETFAMILY reply\n");
        return -1;
    }

    struct genlmsghdr *gh = NLMSG_DATA(nh);
    int attrlen = nh->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
    struct nlattr *na = (struct nlattr *)((char *)gh + GENL_HDRLEN);

    while (attrlen >= sizeof(struct nlattr) && attrlen >= na->nla_len) {
        if (na->nla_type == CTRL_ATTR_FAMILY_ID) {
            return *(unsigned short *)((char *)na + NLA_HDRLEN);
        }
        attrlen -= NLA_ALIGN(na->nla_len);
        na = (struct nlattr *)((char *)na + NLA_ALIGN(na->nla_len));
    }

    return -1;
}

int main(int argc, char **argv) {
    printf("Connecting to Netlink generic socket...\n");
    int fd = socket(AF_NETLINK, SOCK_RAW, NETLINK_GENERIC);
    if (fd < 0) {
        perror("socket");
        return 1;
    }

    struct sockaddr_nl sa;
    memset(&sa, 0, sizeof(sa));
    sa.nl_family = AF_NETLINK;
    if (bind(fd, (struct sockaddr *)&sa, sizeof(sa)) < 0) {
        perror("bind");
        close(fd);
        return 1;
    }

    int nl80211_id = get_family_id(fd, "nl80211");
    if (nl80211_id < 0) {
        fprintf(stderr, "Failed to get nl80211 family id\n");
        close(fd);
        return 1;
    }
    printf("Found nl80211 family id: %d\n", nl80211_id);

    // Look for interface index of wonder0
    unsigned int ifindex = if_nametoindex("wonder0");
    printf("Interface wonder0 index: %u\n", ifindex);
    if (!ifindex) {
        fprintf(stderr, "wonder0 interface not found!\n");
        close(fd);
        return 1;
    }

    // Prepare NL80211_CMD_VENDOR request
    struct nl_req req;
    memset(&req, 0, sizeof(req));
    req.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN);
    req.n.nlmsg_flags = NLM_F_REQUEST;
    req.n.nlmsg_type = nl80211_id;
    req.g.cmd = NL80211_CMD_VENDOR;
    req.g.version = 1;

    // Helper macro to append attr
    char *ptr = (char *)&req + NLMSG_ALIGN(req.n.nlmsg_len);

    // 1. NL80211_ATTR_IFINDEX
    struct nlattr *nla = (struct nlattr *)ptr;
    nla->nla_type = NL80211_ATTR_IFINDEX;
    nla->nla_len = NLA_HDRLEN + sizeof(unsigned int);
    *(unsigned int *)((char *)nla + NLA_HDRLEN) = ifindex;
    ptr += NLA_ALIGN(nla->nla_len);

    // 2. NL80211_ATTR_VENDOR_ID (0x001A11)
    nla = (struct nlattr *)ptr;
    nla->nla_type = NL80211_ATTR_VENDOR_ID;
    nla->nla_len = NLA_HDRLEN + sizeof(unsigned int);
    *(unsigned int *)((char *)nla + NLA_HDRLEN) = WONDER_VENDOR_ID;
    ptr += NLA_ALIGN(nla->nla_len);

    // 3. NL80211_ATTR_VENDOR_SUBCMD (5 = GET_MAC_ADDR)
    nla = (struct nlattr *)ptr;
    nla->nla_type = NL80211_ATTR_VENDOR_SUBCMD;
    nla->nla_len = NLA_HDRLEN + sizeof(unsigned int);
    *(unsigned int *)((char *)nla + NLA_HDRLEN) = WONDER_SUBCMD_GET_MAC_ADDR;
    ptr += NLA_ALIGN(nla->nla_len);

    req.n.nlmsg_len = ptr - (char *)&req;

    printf("Sending NL80211_CMD_VENDOR (subcmd=5 GET_MAC_ADDR)...\n");
    if (send(fd, &req, req.n.nlmsg_len, 0) < 0) {
        perror("send vendor cmd");
        close(fd);
        return 1;
    }

    char recvbuf[2048];
    int ret = recv(fd, recvbuf, sizeof(recvbuf), 0);
    if (ret < 0) {
        perror("recv vendor cmd reply");
        close(fd);
        return 1;
    }

    struct nlmsghdr *nh = (struct nlmsghdr *)recvbuf;
    if (!NLMSG_OK(nh, ret)) {
        fprintf(stderr, "Invalid NLMSG reply\n");
        close(fd);
        return 1;
    }

    if (nh->nlmsg_type == NLMSG_ERROR) {
        struct nlmsgerr *err = NLMSG_DATA(nh);
        fprintf(stderr, "Netlink error response: %d (%s)\n", err->error, strerror(-err->error));
        close(fd);
        return 1;
    }

    printf("Received netlink reply length: %d\n", nh->nlmsg_len);
    // Parse attributes in reply
    struct genlmsghdr *gh = NLMSG_DATA(nh);
    int attrlen = nh->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
    struct nlattr *na = (struct nlattr *)((char *)gh + GENL_HDRLEN);

    while (attrlen >= sizeof(struct nlattr) && attrlen >= na->nla_len) {
        printf("Attr type=%d, len=%d\n", na->nla_type, na->nla_len);
        if (na->nla_type == NL80211_ATTR_VENDOR_DATA || na->nla_type == 1) {
            unsigned char *mac = (unsigned char *)na + NLA_HDRLEN;
            printf("SUCCESS: Received vendor data MAC: %02x:%02x:%02x:%02x:%02x:%02x\n",
                   mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
        }
        attrlen -= NLA_ALIGN(na->nla_len);
        na = (struct nlattr *)((char *)na + NLA_ALIGN(na->nla_len));
    }

    close(fd);
    return 0;
}
