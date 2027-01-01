#include "SMC.h"
#include <sys/socket.h>
#include <sys/un.h>
#include <poll.h>
#include <signal.h>
#include <unistd.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <stdio.h>
#include <launch.h>

static volatile sig_atomic_t stopping;
static void stop(int signalNumber) { stopping = 1; }

// Each session owns only the bits it has explicitly taken over.
static int owned;
static int restore(int bits) {
    if (!bits) return 0;
    for (int attempt=0; attempt<3; attempt++) {
        int mode = smcRead('FS! ', 'ui16');
        if (mode >= 0 && (!(mode & bits) ||
            (!smcWrite('FS! ', mode & ~bits) && !(smcRead('FS! ', 'ui16') & bits)
             && smcRead('FS! ', 'ui16') >= 0))) {
            owned &= ~bits;
            return 0;
        }
        usleep(100000);
    }
    return -1;
}

static int update(int32_t targets[2]) {
    int mode = smcRead('FS! ', 'ui16');
    if (mode < 0 || (mode & owned) != owned) return -1;
    int wanted = (targets[0] != 0) | ((targets[1] != 0) << 1);
    if (restore(owned & ~wanted)) return -1;
    if (!wanted) return 0;
    int cpu = smcRead('TC0F', 'sp78');
    int gpu = smcRead('TG0D', 'sp78');
    if (cpu <= 0 || cpu > 125*256 || gpu > 125*256) return -1;
    for (int i=0; i<2; i++) {
        if (!targets[i]) continue;
        uint32_t offset = i << 16;
        int minimum = smcRead('F0Mn'+offset, 'fpe2');
        int maximum = smcRead('F0Mx'+offset, 'fpe2');
        if (minimum <= 0 || maximum <= minimum || targets[i] < minimum || targets[i] > maximum)
            return -1;
        if (cpu >= 90*256 || gpu >= 90*256) targets[i] = maximum;
    }
    mode = smcRead('FS! ', 'ui16');
    if (mode < 0) return -1;
    owned |= wanted;
    if ((mode & wanted) != wanted && smcWrite('FS! ', mode | wanted)) return -1;
    if ((smcRead('FS! ', 'ui16') & wanted) != wanted) return -1;
    for (int i=0; i<2; i++) {
        if (!targets[i]) continue;
        uint32_t key = 'F0Tg' + (i << 16);
        if (smcRead(key, 'fpe2') != targets[i] &&
            (smcWrite(key, targets[i]) || smcRead(key, 'fpe2') != targets[i])) return -1;
    }
    return 0;
}

static int serve(int fd) {
    struct pollfd client = {.fd=fd,.events=POLLIN};
    int32_t targets[2];
    size_t used=0;
    while (!stopping && poll(&client,1,5000)>0) {
        ssize_t n=read(fd,(char*)targets+used,sizeof(targets)-used);
        if (n<=0) break;
        used+=n;
        if (used<sizeof(targets)) continue;
        used=0;
        if ((targets[0] == 0) != (targets[1] == 0) || update(targets)) break;
        if (write(fd,targets,sizeof(targets)) != sizeof(targets)) break;
        if (!owned) break;
    }
    return restore(owned);
}

int main(int argc, char **argv) {
    if (argc != 2 || geteuid() != 0) return 1;
    char *end;
    unsigned long allowed = strtoul(argv[1], &end, 10);
    if (*end || !allowed || allowed > UINT32_MAX) return 1;
    signal(SIGPIPE, SIG_IGN);
    signal(SIGTERM, stop);
    signal(SIGHUP, stop);
    signal(SIGINT, stop);
    int *sockets;
    size_t count;
    if (launch_activate_socket("FanControl", &sockets, &count) || count != 1) return 1;
    struct pollfd listener = {.fd=sockets[0],.events=POLLIN};
    free(sockets);
    if (smcOpen() || smcRead('FNum','ui8 ') != 2) return 1;
    while (!stopping && poll(&listener,1,15000)>0) {
        int fd = accept(listener.fd,NULL,NULL);
        if (fd < 0) break;
        uid_t uid;
        gid_t gid;
        int failed = 0;
        if (!getpeereid(fd,&uid,&gid) && uid == allowed) {
            struct timeval timeout = {.tv_sec=1};
            setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,sizeof(timeout));
            failed = serve(fd);
        }
        close(fd);
        if (failed) return 2;
    }
    return 0;
}
