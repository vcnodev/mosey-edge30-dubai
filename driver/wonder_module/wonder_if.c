/* wonder_if add <name> | del <name> : create or delete an interface on the "wonder" wiphy */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <net/if.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <linux/netlink.h>
#include <linux/genetlink.h>
#include <linux/nl80211.h>

static void put(struct nlmsghdr *n, int type, const void *d, int len)
{
	struct nlattr *a = (struct nlattr *)((char *)n + NLMSG_ALIGN(n->nlmsg_len));

	a->nla_type = type;
	a->nla_len = NLA_HDRLEN + len;
	memcpy((char *)a + NLA_HDRLEN, d, len);
	n->nlmsg_len = NLMSG_ALIGN(n->nlmsg_len) + NLA_ALIGN(a->nla_len);
}

/* Returns 0 on ACK, negative errno otherwise. *family gets the id on GETFAMILY. */
static int talk(int fd, struct nlmsghdr *n, int *family)
{
	char buf[8192];

	if (send(fd, n, n->nlmsg_len, 0) < 0)
		return -errno;
	for (;;) {
		int len = recv(fd, buf, sizeof(buf), 0);

		if (len < 0)
			return -errno;
		for (struct nlmsghdr *h = (void *)buf; NLMSG_OK(h, len); h = NLMSG_NEXT(h, len)) {
			char *p, *end;

			if (h->nlmsg_type == NLMSG_ERROR)
				return ((struct nlmsgerr *)NLMSG_DATA(h))->error;
			if (!family)
				continue;
			p = (char *)NLMSG_DATA(h) + GENL_HDRLEN;
			end = (char *)h + h->nlmsg_len;
			while (p + NLA_HDRLEN <= end) {
				struct nlattr *a = (void *)p;

				if (a->nla_type == CTRL_ATTR_FAMILY_ID)
					*family = *(unsigned short *)(p + NLA_HDRLEN);
				if (a->nla_len < NLA_HDRLEN)
					break;
				p += NLA_ALIGN(a->nla_len);
			}
		}
	}
}

int main(int argc, char **argv)
{
	struct { struct nlmsghdr n; struct genlmsghdr g; char b[128]; } r;
	struct timeval tv = { 10, 0 };
	unsigned int type = NL80211_IFTYPE_MONITOR, id;
	int fd, family = 0, add, rc;

	if (argc != 3 || (strcmp(argv[1], "add") && strcmp(argv[1], "del"))) {
		fprintf(stderr, "usage: wonder_if add|del <name>\n");
		return 2;
	}
	add = !strcmp(argv[1], "add");

	fd = socket(AF_NETLINK, SOCK_RAW, NETLINK_GENERIC);
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
	memset(&r, 0, sizeof(r));
	r.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN);
	r.n.nlmsg_type = GENL_ID_CTRL;
	r.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK;
	r.g.cmd = CTRL_CMD_GETFAMILY;
	r.g.version = 1;
	put(&r.n, CTRL_ATTR_FAMILY_NAME, "nl80211", 8);
	talk(fd, &r.n, &family);
	if (!family) {
		fprintf(stderr, "nl80211 not found\n");
		return 1;
	}

	memset(&r, 0, sizeof(r));
	r.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN);
	r.n.nlmsg_type = family;
	r.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK;
	if (add) {
		FILE *f = fopen("/sys/class/ieee80211/wonder/index", "r");

		if (!f || fscanf(f, "%u", &id) != 1) {
			fprintf(stderr, "no wonder wiphy\n");
			return 1;
		}
		fclose(f);
		r.g.cmd = NL80211_CMD_NEW_INTERFACE;
		put(&r.n, NL80211_ATTR_WIPHY, &id, 4);
		put(&r.n, NL80211_ATTR_IFNAME, argv[2], strlen(argv[2]) + 1);
		put(&r.n, NL80211_ATTR_IFTYPE, &type, 4);
	} else {
		id = if_nametoindex(argv[2]);
		r.g.cmd = NL80211_CMD_DEL_INTERFACE;
		put(&r.n, NL80211_ATTR_IFINDEX, &id, 4);
	}
	rc = talk(fd, &r.n, NULL);
	if (rc)
		fprintf(stderr, "wonder_if %s %s: %s\n", argv[1], argv[2], strerror(-rc));
	return !!rc;
}
