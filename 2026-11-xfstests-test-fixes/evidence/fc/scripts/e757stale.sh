#!/bin/bash
# Stale fast commit area: fast commit in tid N, then tid N is committed to
# the regular journal, then power failure.  Userspace vs kernel replay.
exec > /vtmp/e757stale.out 2>&1
DEV=/dev/vdc; MNT=/mnt/scratch; mkdir -p $MNT
mke2fs -F -q -t ext4 -O fast_commit $DEV 64M
SZ=$(blockdev --getsz $DEV)
dmsetup create flk --table "0 $SZ flakey $DEV 0 180 0"
mount -t ext4 /dev/mapper/flk $MNT
python3 -c 'import os; fd=os.open("/mnt/scratch/a",os.O_RDWR|os.O_CREAT); os.write(fd,b"x"*8192); d=os.open("/mnt/scratch",os.O_RDONLY); os.fsync(d); os.pwrite(fd,b"y"*4096,65536); os.fsync(fd); os.mkdir("/mnt/scratch/newdir"); os.fsync(d)'
grep -h 'commits' /proc/fs/ext4/dm-*/fc_info
dmsetup suspend --nolockfs flk
dmsetup load flk --table "0 $SZ flakey $DEV 0 0 180 1 drop_writes"
dmsetup resume flk
umount $MNT
dmsetup remove flk
dd if=$DEV of=/tmp/crash.img bs=1M count=64 2>/dev/null
debugfs -R "logdump -a" $DEV 2>&1 | grep 'Found expected\|^tag\|Journal starts'
for E in /usr/sbin/e2fsck /vtmp/e2fsck.patched; do
	dd if=/tmp/crash.img of=$DEV bs=1M 2>/dev/null
	echo "--- $E ($($E -V 2>&1 | head -1))"
	$E -E journal_only -p $DEV; echo "journal_only rc=$?"
	$E -fn $DEV > /tmp/fsck.out 2>&1; echo "e2fsck -fn rc=$?"
	grep -v '^Pass\|^e2fsck 1' /tmp/fsck.out | head -6
	debugfs -R "ls -l /" $DEV 2>/dev/null | awk '{print $NF, $(NF-4)}' | tr '\n' ';'; echo
done
echo "--- kernel"
dd if=/tmp/crash.img of=$DEV bs=1M 2>/dev/null
mount -t ext4 $DEV $MNT; echo "mount rc=$?"; ls -la $MNT | tail -4; umount $MNT
e2fsck -fn $DEV > /dev/null 2>&1; echo "e2fsck -fn rc=$?"
