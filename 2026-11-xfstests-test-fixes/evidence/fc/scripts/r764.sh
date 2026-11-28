#!/bin/bash
# Replay a saved crash image with the kernel, with ftrace.
# usage: r764.sh <image-in-/vtmp> <tag>
IMG=$1; TAG=$2
exec > /vtmp/r764-$TAG.out 2>&1
set -x
uname -r
DEV=/dev/vdc; MNT=/mnt/scratch; mkdir -p $MNT
dd if=/vtmp/$IMG of=$DEV bs=1M conv=sparse 2>/dev/null
T=/sys/kernel/tracing
echo 1 > $T/events/ext4/ext4_fc_replay/enable
echo 1 > $T/events/ext4/ext4_fc_replay_scan/enable
echo jbd2_journal_recover > $T/set_graph_function
echo 14 > $T/max_graph_depth
echo 20000 > $T/buffer_size_kb
echo function_graph > $T/current_tracer
echo > $T/trace
dmesg -C
mount -t ext4 -o block_validity $DEV $MNT; echo mount-rc=$?
echo 0 > $T/tracing_on
cat $T/trace > /vtmp/r764-$TAG.trace
dmesg > /vtmp/r764-$TAG.dmesg
echo nop > $T/current_tracer
echo 1 > $T/tracing_on
if mountpoint -q $MNT; then ls -la $MNT/testdir; umount $MNT; e2fsck -fn $DEV; fi
