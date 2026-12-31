/* davinci_board.h - per-device constants for the KitKat first-stage shim.
 *
 * THESE ARE STARTING VALUES FROM PUBLIC DEVICE TREES, NOT MEASUREMENTS FROM
 * YOUR PHONE. Run ../../../tools/probe-device.sh and compare out/probe/ before
 * letting kkshim map anything inside super. See ../../../HARDWARE.md.
 */
#ifndef DAVINCI_BOARD_H
#define DAVINCI_BOARD_H

/* BOARD_SUPER_PARTITION_SIZE := 6442450944 (6 GiB) => 12582912 sectors.
 * Override at runtime with kk.super.sectors=<n> on the kernel cmdline. */
#define SUPER_SECTORS_EXPECTED 12582912ULL

/* Sector where the unallocated tail of super starts, and its length in
 * 512-byte sectors. 0 disables the mapping entirely (ramdisk /system stays).
 * Fill these in from lpdump/lpunpack output, or pass kk.sys.start=/kk.sys.len=
 * on the cmdline; kkshim refuses to map when they are unset. */
#define KKSYS_START            0ULL
#define KKSYS_LEN              1572864ULL   /* 768 MiB */

/* Name of the (small, stock-unused) partition used for persistent /data.
 * It is only mounted when it carries an ext4 filesystem labelled "kkdata".
 * Never "userdata": that would destroy the stock Android installation. */
#define KKDATA_PARTITION       "cache"

/* ext4 volume labels, checked in the superblock before mounting. */
#define KKSYS_LABEL            "kksystem"
#define KKDATA_LABEL           "kkdata"

/* Where kernel modules and their modprobe metadata live in our ramdisk. */
#define MODDIR                 "/kk/modules"

#endif /* DAVINCI_BOARD_H */
