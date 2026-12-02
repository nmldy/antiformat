// afctl - AntiFormat 底层控制工具
// 直接 ioctl(BLKROSET) 锁定/解锁块设备只读，不依赖外部 blockdev 命令
// 兼容 blockdev 参数写法：--setro / --setrw / --getro
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <linux/fs.h>
#include <errno.h>

int main(int argc, char **argv) {
    const char *op = NULL;
    const char *dev = NULL;
    int i;

    for (i = 1; i < argc; i++) {
        char *a = argv[i];
        if (!strcmp(a, "--setro") || !strcmp(a, "setro")) {
            op = "ro";
        } else if (!strcmp(a, "--setrw") || !strcmp(a, "setrw")) {
            op = "rw";
        } else if (!strcmp(a, "--getro") || !strcmp(a, "getro")) {
            op = "get";
        } else if (!strcmp(a, "-q") || !strcmp(a, "--quiet")) {
        } else {
            dev = a;
        }
    }

    if (!op || !dev) {
        fprintf(stderr, "usage: %s --setro|--setrw|--getro <dev>\n", argv[0]);
        return 2;
    }

    int fd = open(dev, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        fprintf(stderr, "afctl: open %s: %s\n", dev, strerror(errno));
        return 1;
    }

    int ro = 1;
    if (!strcmp(op, "get")) {
        if (ioctl(fd, BLKROGET, &ro) < 0) {
            fprintf(stderr, "afctl: BLKROGET: %s\n", strerror(errno));
            close(fd);
            return 1;
        }
        printf("%d\n", ro);
    } else {
        ro = strcmp(op, "ro") == 0 ? 1 : 0;
        if (ioctl(fd, BLKROSET, &ro) < 0) {
            fprintf(stderr, "afctl: BLKROSET: %s\n", strerror(errno));
            close(fd);
            return 1;
        }
    }

    close(fd);
    return 0;
}
