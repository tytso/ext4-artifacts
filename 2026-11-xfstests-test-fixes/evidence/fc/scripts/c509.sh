#!/bin/bash
# What does the fsync in generic/509 do on a freshly mounted fs?
exec > /vtmp/c509.out 2>&1
export PATH=$PATH:/root/xfstests/bin
DEV=/dev/vdc; MNT=/mnt/scratch; mkdir -p $MNT
uname -r
mke2fs -F -q -t ext4 -O fast_commit $DEV 300M
mount -t ext4 $DEV $MNT
T=/sys/kernel/tracing
echo 1 > $T/events/ext4/ext4_fc_commit_start/enable
echo 1 > $T/events/ext4/ext4_fc_commit_stop/enable
echo 1 > $T/events/jbd2/jbd2_start_commit/enable
echo 1 > $T/events/ext4/ext4_fc_track_inode/enable 2>/dev/null
xfs_io -T -c "pwrite -S 0xab 0 64K" -c "fsync" $MNT
grep -h . /proc/fs/ext4/vdc/fc_info | head -20
grep -v '^#' $T/trace | cut -c1-200 | head -20
umount $MNT
