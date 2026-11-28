#!/bin/bash
# Manual generic/764 sequence with tracing of the fast commit replay.
# usage: m764.sh <tag> [mkfs options]
TAG=${1:-x}; shift
MKFS_OPTS=${*:-"-O inline_data,fast_commit"}
exec > /vtmp/764-$TAG.out 2>&1
set -x
uname -r; e2fsck -V 2>&1 | head -2
DEV=/dev/vdc
MNT=/mnt/scratch; mkdir -p $MNT
mke2fs -F -q -t ext4 $MKFS_OPTS $DEV 300M
SZ=$(blockdev --getsz $DEV)
dmsetup create flk --table "0 $SZ flakey $DEV 0 180 0"
mount -t ext4 -o block_validity /dev/mapper/flk $MNT
mkdir $MNT/testdir
/root/xfstests/src/multi_open_unlink -f $MNT/testdir/foo -F -S -n 1 -s 0
cat /proc/fs/ext4/dm-*/fc_info | head -12
dmsetup suspend --nolockfs flk
dmsetup load flk --table "0 $SZ flakey $DEV 0 0 180 1 drop_writes"
dmsetup resume flk
umount $MNT
dmsetup remove flk
dd if=$DEV of=/vtmp/764-$TAG.img bs=1M count=300 conv=sparse 2>/dev/null
debugfs -R "logdump -a" $DEV > /vtmp/764-$TAG.logdump 2>&1
T=/sys/kernel/tracing
echo 1 > $T/events/ext4/ext4_fc_replay/enable
echo 1 > $T/events/ext4/ext4_fc_replay_scan/enable
echo 'ext4_fc_replay*' > $T/set_graph_function
echo 'jbd2_journal_recover' >> $T/set_graph_function
echo 1 > $T/options/funcgraph-retval 2>/dev/null
echo 12 > $T/max_graph_depth
echo function_graph > $T/current_tracer
echo > $T/trace
dmesg -C
mount -t ext4 -o block_validity $DEV $MNT; echo mount-rc=$?
echo nop > $T/current_tracer
cat $T/trace > /vtmp/764-$TAG.trace
dmesg > /vtmp/764-$TAG.dmesg
ls -la $MNT/testdir
umount $MNT
e2fsck -fn $DEV
