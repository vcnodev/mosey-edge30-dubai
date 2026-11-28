/* txbench <freq> <dst-mac-hex> <my-mac-hex> <frame-bytes> <in-flight> <seconds>
 * speedtx.c plus the time each write() to montx_inject takes. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <time.h>
#define P "/sys/module/wlan/parameters/"
static long now_us(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000000L + t.tv_nsec / 1000; }
static unsigned long get(const char *n) {
    char p[128], b[32] = {0}; snprintf(p, sizeof p, P "%s", n);
    int fd = open(p, O_RDONLY); if (fd < 0) exit(1);
    if (read(fd, b, sizeof b - 1) < 0) exit(1);
    close(fd); return strtoul(b, 0, 10);
}
int main(int argc, char **argv) {
    if (argc != 7) return 2;
    int len = atoi(argv[4]), win = atoi(argv[5]), secs = atoi(argv[6]);
    static char msg[4096];
    int n = snprintf(msg, sizeof msg, "%s 08010000%s%s%s0000aaaa0300000088b5", argv[1], argv[2], argv[3], argv[2]);
    for (int i = 32; i < len; i++) n += snprintf(msg + n, sizeof msg - n, "%02x", i & 0xff);
    unsigned long ok0 = get("montx_ok"), bad0 = get("montx_fail"), sent = 0, refused = 0, lost = 0, done = 0, last = 0;
    int err = 0;
    long wsum = 0, wmax = 0;
    long start = now_us(), end = start + secs * 1000000L, progress = start;
    while (now_us() < end) {
        done = get("montx_ok") - ok0 + get("montx_fail") - bad0;
        if (done != last) { last = done; progress = now_us(); }
        if (sent > done + lost && now_us() - progress > 1500000) { lost = sent - done; progress = now_us(); }
        if ((long)(sent - done - lost) < win) {
            int fd = open(P "montx_inject", O_WRONLY);
            long w0 = now_us(); int ok_w = write(fd, msg, n) == n; long dw = now_us() - w0;
            wsum += dw; if (dw > wmax) wmax = dw;
            if (ok_w) sent++; else { refused++; err = errno; usleep(2000); }
            close(fd);
        } else usleep(300);
    }
    double t = (now_us() - start) / 1e6;
    usleep(1500000);
    unsigned long ok = get("montx_ok") - ok0, bad = get("montx_fail") - bad0;
    printf("write avg=%.2f ms max=%.1f ms | ", sent ? wsum / 1000.0 / sent : 0, wmax / 1000.0);
    printf("size=%d in_flight=%d: sent=%lu ok=%lu failed=%lu no_report=%lu refused=%lu(%s) | %.1f frames/s, %.1f KB/s\n",
           len, win, sent, ok, bad, sent > ok + bad ? sent - ok - bad : 0, refused, refused ? strerror(err) : "-",
           ok / t, ok * (len - 32) / t / 1024);
    return 0;
}
