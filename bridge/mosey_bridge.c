/*
 * mosey_bridge <seconds> <freq>
 *   wonder0 (outgoing, from mosey_server) -> driver inject on wlan0
 *   mon0 (AWDL frames from the air)       -> driver injection into wonder0 RX
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <poll.h>
#include <time.h>
#include <signal.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <linux/if_ether.h>
#include <linux/if_packet.h>

#define P "/sys/module/wlan/parameters/"
static const unsigned char AWDL_BSSID[6] = {0x00, 0x25, 0x00, 0xff, 0x94, 0x73};
static volatile sig_atomic_t stop;
static void on_sig(int s) { stop = 1; }

static int open_if(const char *name) {
    unsigned idx = 0;
    for (int i = 0; i < 300 && !(idx = if_nametoindex(name)); i++) usleep(100000);
    if (!idx) { fprintf(stderr, "%s never appeared\n", name); exit(1); }
    int fd = socket(AF_PACKET, SOCK_RAW, htons(ETH_P_ALL)), sz = 4 << 20;
    struct sockaddr_ll sa = {.sll_family = AF_PACKET, .sll_protocol = htons(ETH_P_ALL), .sll_ifindex = idx};
    if (fd < 0 || bind(fd, (void *)&sa, sizeof sa)) { perror(name); exit(1); }
    setsockopt(fd, SOL_SOCKET, SO_RCVBUFFORCE, &sz, sizeof sz);
    return fd;
}

/*
 * A packet socket bound to an interface that is down holds ENETDOWN until it is
 * read, and poll() returns at once all that time. Reading SO_ERROR clears it.
 */
static void clear_error(int fd) {
    int e; socklen_t l = sizeof e;
    getsockopt(fd, SOL_SOCKET, SO_ERROR, &e, &l);
}

/*
 * if_nametoindex() opens and closes a socket on every call, and Android's
 * system_server is told about each closed one. Use one socket we keep instead.
 */
static unsigned if_index(int ctl, const char *name) {
    struct ifreq r = {0};
    strncpy(r.ifr_name, name, IFNAMSIZ - 1);
    return ioctl(ctl, SIOCGIFINDEX, &r) ? 0 : r.ifr_ifindex;
}

/* frames the kernel dropped because we read too slowly (reading resets the count) */
static void count_drops(int fd, long *total) {
    struct tpacket_stats s; socklen_t l = sizeof s;
    if (!getsockopt(fd, SOL_PACKET, PACKET_STATISTICS, &s, &l)) *total += s.tp_drops;
}

static int param_write(const char *name, const char *s, int n) {
    char path[128]; snprintf(path, sizeof path, P "%s", name);
    int fd = open(path, O_WRONLY); if (fd < 0) return -errno;
    int rc = write(fd, s, n) == n ? 0 : -errno;
    close(fd); return rc;
}

static int hex(char *o, const unsigned char *d, int n) {
    static const char h[] = "0123456789abcdef";
    for (int i = 0; i < n; i++) { o[2 * i] = h[d[i] >> 4]; o[2 * i + 1] = h[d[i] & 15]; }
    o[2 * n] = 0; return 2 * n;
}

static int txmax, rxmax;
struct { long tx_ctl, tx_data, tx_err, tx_big, rx_ctl, rx_data, rx_to_us, rx_err, rx_big; } st;
static unsigned char peers[32][6]; static int npeers; static long peer_frames[32];

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    unsigned freq = atoi(argv[2]);
    signal(SIGTERM, on_sig); signal(SIGINT, on_sig);
    int w = open_if("wonder0"), m = open_if("mon0");
    int ctl = socket(AF_INET, SOCK_DGRAM, 0);
    if (ctl < 0) return 1;
    unsigned widx = if_index(ctl, "wonder0"); int rebinds = 0;
    unsigned char me[6];
    struct ifreq ifr = {0}; strcpy(ifr.ifr_name, "wlan0");
    if (ioctl(w, SIOCGIFHWADDR, &ifr)) return 1;
    memcpy(me, ifr.ifr_hwaddr.sa_data, 6);

    static unsigned char b[8192]; static char msg[8192];
    time_t end = time(NULL) + atoi(argv[1]), report = time(NULL) + 5;
    int last_tx_err = 0, last_rx_err = 0;
    long drop_w = 0, drop_m = 0;
    while (!stop && time(NULL) < end) {
        struct pollfd p[2] = {{w, POLLIN, 0}, {m, POLLIN, 0}};
        poll(p, 2, 200);
        if (p[0].revents & POLLERR) clear_error(w);
        if (p[1].revents & POLLERR) clear_error(m);
        /* mosey_server recreates wonder0, which silently orphans our socket */
        unsigned now_idx = if_index(ctl, "wonder0");
        if (now_idx && now_idx != widx) {
            close(w); w = open_if("wonder0"); widx = now_idx; rebinds++;
            printf("wonder0 recreated, rebound to ifindex %u\n", widx);
            continue;
        }
        if (p[0].revents & POLLIN) {
            struct sockaddr_ll from; socklen_t fl = sizeof from;
            int n = recvfrom(w, b, sizeof b, 0, (void *)&from, &fl);
            if (n > 8 && from.sll_pkttype == PACKET_OUTGOING) {
                int rt = b[2] | b[3] << 8, len = n - rt;
                if (len >= 24) {
                    if (len > txmax) txmax = len;
                    if (len > 2000) st.tx_big++;
                    else {
                        int k = sprintf(msg, "%u ", freq);
                        k += hex(msg + k, b + rt, len);
                        int rc = param_write("montx_inject", msg, k);
                        if (rc) { st.tx_err++; last_tx_err = -rc; }
                        else if ((b[rt] & 0x0c) == 0x08) st.tx_data++; else st.tx_ctl++;
                    }
                }
            }
        }
        if (p[1].revents & POLLIN) {
            int n = recv(m, b, sizeof b, 0);
            if (n > 8) {
                int rt = b[2] | b[3] << 8;
                unsigned char *f = b + rt; int len = n - rt;
                /* AWDL frames from others: broadcast/multicast, or addressed to us */
                if (len >= 24 && (f[0] & 0x0c) != 0x04 && !memcmp(f + 16, AWDL_BSSID, 6) &&
                    memcmp(f + 10, me, 6) && ((f[4] & 1) || !memcmp(f + 4, me, 6))) {
                    if (n > rxmax) rxmax = n;
                    if (n > 2040) st.rx_big++;
                    else {
                        int k = hex(msg, b, n);
                        int rc = param_write("montx_rx", msg, k);
                        if (rc) { st.rx_err++; last_rx_err = -rc; }
                        else if ((f[0] & 0x0c) == 0x08) st.rx_data++; else st.rx_ctl++;
                        if (!memcmp(f + 4, me, 6)) st.rx_to_us++;
                        int i; for (i = 0; i < npeers; i++) if (!memcmp(peers[i], f + 10, 6)) break;
                        if (i == npeers && npeers < 32) memcpy(peers[npeers++], f + 10, 6);
                        if (i < 32) peer_frames[i]++;
                    }
                }
            }
        }
        if (time(NULL) >= report) {
            report += 5;
            count_drops(w, &drop_w); count_drops(m, &drop_m);
            printf("drops wonder0=%ld mon0=%ld\n", drop_w, drop_m);
            printf("tx ctl=%ld data=%ld err=%ld(%s) big=%ld | rx ctl=%ld data=%ld to_us=%ld err=%ld(%s) big=%ld senders=%d rebinds=%d max_tx=%d max_rx=%d\n",
                   st.tx_ctl, st.tx_data, st.tx_err, st.tx_err ? strerror(last_tx_err) : "-", st.tx_big,
                   st.rx_ctl, st.rx_data, st.rx_to_us, st.rx_err, st.rx_err ? strerror(last_rx_err) : "-", st.rx_big, npeers, rebinds, txmax, rxmax);
            fflush(stdout);
        }
    }
    return 0;
}
