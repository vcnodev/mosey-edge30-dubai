/* wcap <ifname> <seconds> <out.pcap> <linktype>: capture both directions to pcap */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <poll.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <linux/if_ether.h>
#include <linux/if_packet.h>
int main(int argc, char **argv) {
    if (argc != 5) return 2;
    unsigned idx = 0;
    for (int i = 0; i < 600 && !(idx = if_nametoindex(argv[1])); i++) usleep(100000);
    if (!idx) { printf("%s never appeared\n", argv[1]); return 1; }
    int fd = socket(AF_PACKET, SOCK_RAW, htons(ETH_P_ALL));
    struct sockaddr_ll sa = {.sll_family = AF_PACKET, .sll_protocol = htons(ETH_P_ALL), .sll_ifindex = idx};
    if (fd < 0 || bind(fd, (void *)&sa, sizeof sa)) { perror("bind"); return 1; }
    int sz = 8 << 20; setsockopt(fd, SOL_SOCKET, SO_RCVBUFFORCE, &sz, sizeof sz);
    FILE *o = fopen(argv[3], "wb"); if (!o) return 1;
    unsigned hdr[6] = {0xa1b2c3d4, 0x00040002, 0, 0, 65535, atoi(argv[4])};
    fwrite(hdr, 4, 6, o);
    static unsigned char b[65536]; long n_pk = 0; time_t end = time(NULL) + atoi(argv[2]);
    while (time(NULL) < end) {
        struct pollfd p = {fd, POLLIN, 0};
        if (poll(&p, 1, 200) <= 0) continue;
        int n = recv(fd, b, sizeof b, 0);
        if (n <= 0) continue;
        struct timeval tv; gettimeofday(&tv, 0);
        unsigned rec[4] = {tv.tv_sec, tv.tv_usec, n, n};
        fwrite(rec, 4, 4, o); fwrite(b, 1, n, o); fflush(o); n_pk++;
    }
    printf("%s: %ld packets\n", argv[1], n_pk);
    return 0;
}
