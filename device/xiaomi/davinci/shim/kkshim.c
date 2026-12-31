/*
 * kkshim: first-stage /init for booting 32-bit AOSP 4.4.4 natively on the
 * Xiaomi Mi 9T / Redmi K20 (davinci, SM6150, stock 4.14 kernel).
 *
 * Boot chain: boot.img header v1 -> stock Image.gz-dtb + our ramdisk, where
 * /init is this (arm64, static) binary and /init.kk is KitKat's own init.
 * Unlike diting's GKI 5.10, this kernel has devtmpfs (CONFIG_DEVTMPFS=y) and
 * no vendor_boot ramdisk, so there is nothing to concatenate and no need to
 * build /dev by hand. What remains for the shim:
 *
 *   1. mount proc/sysfs, open /dev/kmsg and pstore pmsg, read /proc/cmdline,
 *   2. load the stock kernel modules (small modprobe over modules.dep), which
 *      brings up UFS, display (msm_drm/SDE), touch and USB,
 *   3. create /dev/block/<name> nodes from /sys/class/block/<name>/dev,
 *   4. mount /data from a small partition labelled "kkdata" (or tmpfs),
 *   5. optionally map the unallocated tail of super with dm-linear and mount
 *      the ext4 "kksystem" image there read-only over the ramdisk's /system,
 *   6. fork+exec /init.kk and supervise it: reap orphans, dead-man switch,
 *      dump logs to /dev/kmsg, reboot on failure.
 *
 * Safety: kkshim NEVER writes to a partition. The dm-linear target for the
 * super tail is created read-only by default and only if the super size and the
 * ext4 label match; set kk.system=rw explicitly to allow remounting rw.
 *
 * Build (static arm64, NDK):
 *   aarch64-linux-android24-clang -O2 -static -s -Wall -o kkshim kkshim.c
 * Host syntax check: gcc -fsyntax-only kkshim.c
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/dm-ioctl.h>
#include <linux/reboot.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/klog.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "davinci_board.h"

#define DEADLINE 120            /* seconds before the dead-man switch fires */
#define KEEP_FILE "/dev/.kk_keep"

static int kmsg = -1;
static int pmsg = -1;           /* ramoops pmsg: survives a warm reset */
static int verbose = 1;
static int stop_stage = 99;     /* kk.stage=N: stop after stage N */
static int stop_chain;          /* kk.chain=1: exec /init.stock instead */
static int system_rw;           /* kk.system=rw: allow rw dm target */
static char cmdline[8192];
static char **saved_argv;

static void klog(const char *fmt, ...)
{
    char buf[512];
    va_list ap;
    int n = snprintf(buf, sizeof(buf), "<6>kkshim: ");
    va_start(ap, fmt);
    n += vsnprintf(buf + n, sizeof(buf) - n, fmt, ap);
    va_end(ap);
    if (n >= (int)sizeof(buf))
        n = sizeof(buf) - 1;
    if (kmsg >= 0)
        write(kmsg, buf, n);
    if (pmsg >= 0)
        write(pmsg, buf + 3, n - 3);    /* without the <6> prefix */
}

/* ---- kernel command line helpers ---------------------------------------- */

static void read_cmdline(void)
{
    int fd = open("/proc/cmdline", O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return;
    ssize_t n = read(fd, cmdline, sizeof(cmdline) - 1);
    close(fd);
    if (n <= 0)
        return;
    cmdline[n] = 0;
    cmdline[strcspn(cmdline, "\n")] = 0;
}

/* Returns the value of "key=" as unsigned long long, or dflt when absent. */
static unsigned long long cmdline_num(const char *key, unsigned long long dflt)
{
    char pat[128];
    snprintf(pat, sizeof(pat), "%s=", key);
    char *p = strstr(cmdline, pat);
    if (!p)
        return dflt;
    /* only match at a token boundary */
    if (p != cmdline && p[-1] != ' ')
        return dflt;
    return strtoull(p + strlen(pat), NULL, 0);
}

static int cmdline_has(const char *token)
{
    size_t len = strlen(token);
    for (char *p = cmdline; (p = strstr(p, token)); p += len) {
        if ((p == cmdline || p[-1] == ' ') && (p[len] == 0 || p[len] == ' '))
            return 1;
    }
    return 0;
}

/* Copies the value of "key=" into out; returns 0 on success. */
static int cmdline_str(const char *key, char *out, size_t len)
{
    char pat[128];
    snprintf(pat, sizeof(pat), "%s=", key);
    char *p = strstr(cmdline, pat);
    if (!p || (p != cmdline && p[-1] != ' '))
        return -1;
    p += strlen(pat);
    size_t n = strcspn(p, " ");
    if (n >= len)
        n = len - 1;
    memcpy(out, p, n);
    out[n] = 0;
    return 0;
}

/* ---- tiny modprobe ------------------------------------------------------- */

static char *depbuf, *softbuf, *optbuf;
static int nfail;

static char *slurp(const char *path)
{
    FILE *f = fopen(path, "r");
    if (!f)
        return NULL;
    fseek(f, 0, SEEK_END);
    long len = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *b = calloc(1, len + 2);
    if (!b) { fclose(f); return NULL; }
    b[0] = '\n';                    /* every line starts after a newline */
    if (fread(b + 1, 1, len, f) != (size_t)len) { /* short read is fine */ }
    fclose(f);
    return b;
}

/* module name = basename without .ko, '-' -> '_' */
static void modname(const char *file, char *out, size_t len)
{
    const char *b = strrchr(file, '/');
    snprintf(out, len, "%s", b ? b + 1 : file);
    char *dot = strstr(out, ".ko");
    if (dot)
        *dot = 0;
    for (char *c = out; *c; c++)
        if (*c == '-')
            *c = '_';
}

/* "options <name> <opts...>" from modules.options */
static const char *module_options(const char *name)
{
    static char out[1024];
    char line[1024];
    size_t len = strlen(name);
    out[0] = 0;
    if (!optbuf)
        return out;
    for (char *l = optbuf; (l = strstr(l, "\noptions ")); l++) {
        size_t k = strcspn(l + 1, "\n");
        if (k >= sizeof(line))
            continue;
        memcpy(line, l + 1, k);
        line[k] = 0;
        char *p = line + 8;         /* strlen("options ") */
        if (strncmp(p, name, len) || p[len] != ' ')
            continue;
        snprintf(out, sizeof(out), "%s", p + len + 1);
        break;
    }
    /* modprobe-style "<module>.<param>=<value>" tokens from the cmdline */
    char copy[sizeof(cmdline)], *save;
    snprintf(copy, sizeof(copy), "%s", cmdline);
    for (char *t = strtok_r(copy, " ", &save); t; t = strtok_r(NULL, " ", &save)) {
        char *dot = strchr(t, '.'), *eq = strchr(t, '=');
        if (!dot || (eq && eq < dot))
            continue;
        *dot = 0;
        char mn[128];
        modname(t, mn, sizeof(mn));
        if (strcmp(mn, name))
            continue;
        size_t ol = strlen(out);
        snprintf(out + ol, sizeof(out) - ol, "%s%s", ol ? " " : "", dot + 1);
    }
    return out;
}

/* Finds the .ko file of a module name (either spelling) in modules.dep. */
static int file_of(const char *name, char *out, size_t len)
{
    char want[128];
    modname(name, want, sizeof(want));
    for (char *l = depbuf; l && (l = strstr(l, "\n" MODDIR "/")); l++) {
        const char *f = l + strlen("\n" MODDIR "/");
        size_t k = strcspn(f, ":");
        if (k >= 128)
            continue;
        char file[128], n[128];
        memcpy(file, f, k);
        file[k] = 0;
        modname(file, n, sizeof(n));
        if (!strcmp(n, want)) {
            snprintf(out, len, "%s", file);
            return 0;
        }
    }
    return -1;
}

static char tried[600][64];
static int ntried;

static int was_tried(const char *name)
{
    for (int i = 0; i < ntried; i++)
        if (!strcmp(tried[i], name))
            return 1;
    if (ntried < 600)
        snprintf(tried[ntried++], sizeof(tried[0]), "%.63s", name);
    return 0;
}

static int load_module(const char *file)
{
    char path[256], name[128];
    snprintf(path, sizeof(path), MODDIR "/%s", file);
    modname(file, name, sizeof(name));

    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        klog("open %s: %s\n", path, strerror(errno));
        nfail++;
        return -1;
    }
    const char *opts = module_options(name);
    if (opts[0])
        klog("options %s: %s\n", name, opts);
    if (verbose)
        klog("load %s\n", file);
    int r = syscall(__NR_finit_module, fd, opts, 0);
    int err = errno;
    close(fd);
    if (r < 0 && err != EEXIST) {
        nfail++;
        klog("finit_module %s: %s\n", file, strerror(err));
        return -1;
    }
    return 0;
}

static void load_with_deps(const char *file, int depth);

/* "softdep <mod> pre: a b post: c" */
static void load_softdeps(const char *name, const char *which, int depth)
{
    if (!softbuf)
        return;
    for (char *l = softbuf; (l = strstr(l, "\nsoftdep ")); l++) {
        char line[512], n[128];
        size_t k = strcspn(l + 1, "\n");
        if (k >= sizeof(line))
            continue;
        memcpy(line, l + 1, k);
        line[k] = 0;
        char *save, *t = strtok_r(line, " ", &save);
        t = strtok_r(NULL, " ", &save);
        if (!t)
            continue;
        modname(t, n, sizeof(n));
        if (strcmp(n, name))
            continue;
        int on = 0;
        while ((t = strtok_r(NULL, " ", &save))) {
            if (!strcmp(t, "pre:") || !strcmp(t, "post:")) {
                on = !strcmp(t, which);
                continue;
            }
            char f[128];
            if (on && file_of(t, f, sizeof(f)) == 0)
                load_with_deps(f, depth + 1);
        }
    }
}

static void load_with_deps(const char *file, int depth)
{
    char name[128];
    modname(file, name, sizeof(name));
    if (depth > 16 || was_tried(name))
        return;
    load_softdeps(name, "pre:", depth);
    char key[160];
    snprintf(key, sizeof(key), "\n" MODDIR "/%s:", file);
    char *line = depbuf ? strstr(depbuf, key) : NULL;
    if (line) {
        char deps[4096];
        line += strlen(key);
        size_t n = strcspn(line, "\n");
        if (n >= sizeof(deps))
            n = sizeof(deps) - 1;
        memcpy(deps, line, n);
        deps[n] = 0;
        char *names[128], *save;
        int cnt = 0;
        for (char *t = strtok_r(deps, " ", &save); t && cnt < 128;
             t = strtok_r(NULL, " ", &save))
            names[cnt++] = t;
        /* modprobe order: the last listed dependency is the most basic */
        for (int i = cnt - 1; i >= 0; i--) {
            const char *b = strrchr(names[i], '/');
            load_with_deps(b ? b + 1 : names[i], depth + 1);
        }
    }
    load_module(file);
    load_softdeps(name, "post:", depth);
}

static void load_modules(const char *list)
{
    FILE *f = fopen(list, "r");
    if (!f) {
        klog("no %s: %s\n", list, strerror(errno));
        return;
    }
    char line[256];
    int ok = 0;
    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    while (fgets(line, sizeof(line), f)) {
        line[strcspn(line, "\r\n")] = 0;
        if (!line[0] || line[0] == '#')
            continue;
        load_with_deps(line, 0);
        ok++;
    }
    fclose(f);
    clock_gettime(CLOCK_MONOTONIC, &t1);
    klog("modules from %s: %d listed, %d failures, %ld ms\n", list, ok, nfail,
         (long)((t1.tv_sec - t0.tv_sec) * 1000 +
                (t1.tv_nsec - t0.tv_nsec) / 1000000));
}

/* ---- device nodes, partitions, mounts ------------------------------------ */

static void make_block_nodes(void)
{
    mkdir("/dev/block", 0755);
    DIR *d = opendir("/sys/class/block");
    if (!d)
        return;
    struct dirent *de;
    int n = 0;
    while ((de = readdir(d))) {
        char path[320], buf[32];
        unsigned maj, min;
        if (de->d_name[0] == '.')
            continue;
        snprintf(path, sizeof(path), "/sys/class/block/%s/dev", de->d_name);
        int fd = open(path, O_RDONLY | O_CLOEXEC);
        if (fd < 0)
            continue;
        ssize_t len = read(fd, buf, sizeof(buf) - 1);
        close(fd);
        if (len <= 0)
            continue;
        buf[len] = 0;
        if (sscanf(buf, "%u:%u", &maj, &min) != 2)
            continue;
        snprintf(path, sizeof(path), "/dev/block/%s", de->d_name);
        if (mknod(path, S_IFBLK | 0600, makedev(maj, min)) == 0)
            n++;
    }
    closedir(d);
    klog("created %d /dev/block nodes\n", n);
}

/* Finds /dev/block/<kernel name> by PARTNAME= in sysfs uevent. */
static int find_part(const char *partname, char *out, size_t len)
{
    DIR *d = opendir("/sys/class/block");
    if (!d)
        return -1;
    struct dirent *de;
    int found = -1;
    while ((de = readdir(d))) {
        char path[320], line[128], want[128];
        snprintf(want, sizeof(want), "PARTNAME=%s\n", partname);
        snprintf(path, sizeof(path), "/sys/class/block/%s/uevent", de->d_name);
        FILE *f = fopen(path, "r");
        if (!f)
            continue;
        while (fgets(line, sizeof(line), f)) {
            if (!strcmp(line, want)) {
                if (strlen(de->d_name) + 12 >= len)
                    continue;
                snprintf(out, len, "/dev/block/%s", de->d_name);
                found = 0;
                break;
            }
        }
        fclose(f);
        if (found == 0)
            break;
    }
    closedir(d);
    return found;
}

/* Reads the number of 512-byte sectors of a /dev/block/<name> node. */
static unsigned long long part_sectors(const char *dev)
{
    char path[256];
    const char *b = strrchr(dev, '/');
    snprintf(path, sizeof(path), "/sys/class/block/%s/size", b ? b + 1 : dev);
    FILE *f = fopen(path, "r");
    unsigned long long n = 0;
    if (f) {
        if (fscanf(f, "%llu", &n) != 1)
            n = 0;
        fclose(f);
    }
    return n;
}

/* ext4 superblock check: magic 0xEF53 at 0x38, volume label at 0x78. */
static int has_ext4_label(const char *dev, const char *label)
{
    unsigned char sb[1024];
    int fd = open(dev, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return 0;
    int ok = pread(fd, sb, sizeof(sb), 1024) == sizeof(sb) &&
             sb[0x38] == 0x53 && sb[0x39] == 0xef &&
             !strncmp((char *)sb + 0x78, label, 16);
    close(fd);
    return ok;
}

/* Persistent /data: a small stock-unused partition (default "cache"), and
 * ONLY when it carries an ext4 filesystem labelled "kkdata". Otherwise /data
 * is tmpfs. "userdata" is never touched. Override with kk.data.part=<name>. */
static void mount_data(void)
{
    char part[64] = KKDATA_PARTITION, dev[64] = "";
    cmdline_str("kk.data.part", part, sizeof(part));
    if (!strcmp(part, "userdata") || !strcmp(part, "super") ||
        !strcmp(part, "cust") || !strcmp(part, "system") ||
        !strcmp(part, "vendor") || !strcmp(part, "efs") ||
        !strcmp(part, "persist") || !strcmp(part, "modem")) {
        klog("/data: refusing to use %s\n", part);
    } else if (find_part(part, dev, sizeof(dev)) == 0) {
        if (has_ext4_label(dev, KKDATA_LABEL) &&
            mount(dev, "/data", "ext4", MS_NOSUID | MS_NODEV | MS_NOATIME, "") == 0) {
            klog("/data: %s (%s, ext4 %s)\n", dev, part, KKDATA_LABEL);
            return;
        }
        klog("/data: %s (%s) has no ext4 %s, using tmpfs\n", dev, part, KKDATA_LABEL);
    } else {
        klog("/data: no partition %s, using tmpfs\n", part);
    }
    if (mount("tmpfs", "/data", "tmpfs", MS_NOSUID | MS_NODEV,
              "mode=0771,uid=1000,gid=1000") < 0)
        klog("/data: tmpfs mount: %s\n", strerror(errno));
}

static void dm_init_io(struct dm_ioctl *io, size_t size, const char *name)
{
    memset(io, 0, size);
    io->version[0] = 4;
    io->data_size = size;
    io->data_start = sizeof(*io);
    snprintf(io->name, sizeof(io->name), "%s", name);
}

/* /system from the unallocated tail of super, mapped read-only with a
 * device-mapper linear target (KitKat has no dmsetup / dynamic partitions).
 * Only enabled when kk.sys.start=<sector> (or KKSYS_START in davinci_board.h)
 * is set AND the super size matches AND the ext4 label is "kksystem".
 * With kk.system=ramdisk the ramdisk's own /system stays. */
static void mount_system(void)
{
    if (cmdline_has("kk.system=ramdisk")) {
        klog("/system: ramdisk (kk.system=ramdisk)\n");
        return;
    }
    unsigned long long start = cmdline_num("kk.sys.start", KKSYS_START);
    unsigned long long len = cmdline_num("kk.sys.len", KKSYS_LEN);
    unsigned long long want = cmdline_num("kk.super.sectors", SUPER_SECTORS_EXPECTED);
    if (!start || !len || !want) {
        klog("/system: no super tail configured (kk.sys.start), ramdisk\n");
        return;
    }

    char super[64] = "";
    if (find_part("super", super, sizeof(super)) < 0) {
        klog("/system: no super partition, ramdisk\n");
        return;
    }
    unsigned long long sectors = part_sectors(super);
    if (sectors != want) {
        klog("/system: super has %llu sectors, expected %llu, ramdisk\n", sectors, want);
        return;
    }
    if (start + len > sectors) {
        klog("/system: tail %llu+%llu exceeds super, ramdisk\n", start, len);
        return;
    }

    int fd = open("/dev/device-mapper", O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        klog("/system: no device-mapper (%s), ramdisk\n", strerror(errno));
        return;
    }
    char buf[4096];
    struct dm_ioctl *io = (struct dm_ioctl *)buf;
    dm_init_io(io, sizeof(buf), "kk_sys");
    if (ioctl(fd, DM_DEV_CREATE, io) < 0 && errno != EBUSY) {
        klog("/system: DM_DEV_CREATE: %s, ramdisk\n", strerror(errno));
        close(fd);
        return;
    }
    dm_init_io(io, sizeof(buf), "kk_sys");
    io->flags = system_rw ? 0 : DM_READONLY_FLAG;
    io->target_count = 1;
    struct dm_target_spec *t = (struct dm_target_spec *)(buf + sizeof(*io));
    t->sector_start = 0;
    t->length = len;
    snprintf(t->target_type, sizeof(t->target_type), "linear");
    char *params = (char *)(t + 1);
    snprintf(params, 128, "%s %llu", super, start);
    t->next = (sizeof(*t) + strlen(params) + 1 + 7) & ~7u;
    if (ioctl(fd, DM_TABLE_LOAD, io) < 0) {
        klog("/system: DM_TABLE_LOAD: %s, ramdisk\n", strerror(errno));
        close(fd);
        return;
    }
    dm_init_io(io, sizeof(buf), "kk_sys");
    if (ioctl(fd, DM_DEV_SUSPEND, io) < 0) {   /* no SUSPEND flag: resume */
        klog("/system: resume: %s, ramdisk\n", strerror(errno));
        close(fd);
        return;
    }
    close(fd);

    char node[64];
    snprintf(node, sizeof(node), "/dev/block/dm-%u", minor(io->dev));
    mknod(node, S_IFBLK | 0600, io->dev);
    if (!has_ext4_label(node, KKSYS_LABEL)) {
        klog("/system: %s has no ext4 %s, ramdisk\n", node, KKSYS_LABEL);
        return;
    }
    if (mount(node, "/system", "ext4", MS_RDONLY | MS_NOATIME, "") < 0) {
        klog("/system: mount %s: %s, ramdisk\n", node, strerror(errno));
        return;
    }
    klog("/system: %s (super tail %llu+%llu, ext4 %s)\n",
         node, start, len, KKSYS_LABEL);
}

/* ---- staging, supervision ------------------------------------------------ */

static void reboot_now(const char *why, const char *target)
{
    klog("rebooting: %s\n", why);
    sync();
    if (fork() == 0) {
        sleep(15);
        int fd = open("/proc/sysrq-trigger", O_WRONLY);
        klog("orderly reboot hung, sysrq-b (fd %d)\n", fd);
        if (fd >= 0)
            write(fd, "b", 1);
        _exit(1);
    }
    if (target)
        syscall(__NR_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2,
                LINUX_REBOOT_CMD_RESTART2, target);
    else
        reboot(RB_AUTOBOOT);
    klog("reboot() returned: %s\n", strerror(errno));
    for (;;)
        pause();
}

/* kk.stage=N: reboot after stage N when bisecting a hang without a screen.
 * kk.chain=1: exec /init.stock (if packed) instead, to return to stock MIUI. */
static void stage(int n, const char *what)
{
    klog("stage %d: %s\n", n, what);
    if (n < stop_stage)
        return;
    if (stop_chain) {
        klog("chaining to /init.stock\n");
        umount2("/sys", MNT_DETACH);
        umount2("/proc", MNT_DETACH);
        if (kmsg >= 0) close(kmsg);
        if (pmsg >= 0) close(pmsg);
        saved_argv[0] = "/init";
        execv("/init.stock", saved_argv);
        klog("execv /init.stock: %s\n", strerror(errno));
    }
    sleep(2);
    reboot_now("kk.stage reached", "bootloader");
}

static void supervise(pid_t kk)
{
    int kept = 0;
    char why[128];
    for (int t = 0;; t++) {
        int st;
        pid_t p;
        while ((p = waitpid(-1, &st, WNOHANG)) > 0) {
            if (p != kk)
                continue;
            if (WIFSIGNALED(st))
                snprintf(why, sizeof(why), "init.kk killed by signal %d", WTERMSIG(st));
            else
                snprintf(why, sizeof(why), "init.kk exited with %d", WEXITSTATUS(st));
            klog("%s\n", why);
            sync();
            reboot_now(why, NULL);
        }
        if (!kept && access(KEEP_FILE, F_OK) == 0) {
            kept = 1;
            klog("%s found, staying up\n", KEEP_FILE);
        }
        if (!kept && t == DEADLINE) {
            snprintf(why, sizeof(why), "no %s after %d s", KEEP_FILE, DEADLINE);
            sync();
            reboot_now(why, NULL);
        }
        sleep(1);
    }
}

int main(int argc, char **argv)
{
    (void)argc;
    saved_argv = argv;
    umask(0);
    mkdir("/dev", 0755);
    mkdir("/proc", 0755);
    mkdir("/sys", 0755);
    mount("proc", "/proc", "proc", 0, NULL);
    mount("sysfs", "/sys", "sysfs", 0, NULL);

    kmsg = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);
    pmsg = open("/dev/pmsg0", O_WRONLY | O_CLOEXEC);   /* optional */
    read_cmdline();
    stop_stage = (int)cmdline_num("kk.stage", 99);
    stop_chain = cmdline_has("kk.chain=1");
    system_rw = cmdline_has("kk.system=rw");
    klog("KitKat shim starting (davinci, pmsg %s, stop after stage %d)\n",
         pmsg >= 0 ? "ok" : "missing", stop_stage);
    klog("cmdline: %s\n", cmdline);
    stage(0, "proc/sys mounted, log channel up");

    depbuf = slurp(MODDIR "/modules.dep");
    softbuf = slurp(MODDIR "/modules.softdep");
    optbuf = slurp(MODDIR "/modules.options");
    if (!depbuf)
        klog("no %s/modules.dep: modules must already be in the kernel\n", MODDIR);
    /* Qualcomm's restart path lives in modules; load it first so a reboot
     * after a failed stage works reliably. */
    if (depbuf) {
        load_with_deps("qcom-dload-mode.ko", 0);
        load_with_deps("qcom-reboot-reason.ko", 0);
        load_with_deps("reboot-mode.ko", 0);
    }
    stage(1, "reboot modules loaded");

    make_block_nodes();
    load_modules(MODDIR "/modules.load");       /* UFS, SDE/display, USB, touch */
    stage(2, "modules loaded");

    mount_data();
    mount_system();
    stage(3, "about to exec /init.kk");

    /* Let KitKat's init build its own /dev, /proc and /sys. */
    umount2("/sys", MNT_DETACH);
    umount2("/proc", MNT_DETACH);

    klog("starting /init.kk\n");
    pid_t kk = fork();
    if (kk == 0) {
        if (kmsg >= 0) close(kmsg);
        if (pmsg >= 0) close(pmsg);
        argv[0] = "/init";
        execv("/init.kk", argv);
        klog("execv /init.kk: %s\n", strerror(errno));
        _exit(127);
    }
    supervise(kk);
    return 0;
}
