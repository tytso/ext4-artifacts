#!/bin/bash
# Minimal reproducer for the e2fsck fast commit replay superblock bug:
# first mount of a fresh fs, one full commit (which journals the superblock
# because of s_last_mounted; forced with fsync() of a directory so that the
# journalled superblock is not checkpointed, as sync() would do), one fast
# commit, power failure, then userspace journal replay.
exec > /vtmp/e757min.out 2>&1
DEV=/dev/vdc; MNT=/mnt/scratch; mkdir -p $MNT
for MK in "-O fast_commit" "-O inline_data,fast_commit"; do
	echo "=========== mkfs $MK"
	mke2fs -F -q -t ext4 $MK $DEV 64M
	SZ=$(blockdev --getsz $DEV)
	dmsetup create flk --table "0 $SZ flakey $DEV 0 180 0"
	mount -t ext4 /dev/mapper/flk $MNT
	python3 -c 'import os; fd=os.open("/mnt/scratch/a",os.O_RDWR|os.O_CREAT); os.write(fd,b"x"*8192); d=os.open("/mnt/scratch",os.O_RDONLY); os.fsync(d); os.pwrite(fd,b"y"*4096,65536); os.fsync(fd)'
	grep -h 'commits' /proc/fs/ext4/dm-*/fc_info
	dmsetup suspend --nolockfs flk
	dmsetup load flk --table "0 $SZ flakey $DEV 0 0 180 1 drop_writes"
	dmsetup resume flk
	umount $MNT
	dmsetup remove flk
	dd if=$DEV of=/tmp/crash.img bs=1M count=64 2>/dev/null
	debugfs -R "logdump -a" $DEV 2>&1 | grep 'FS block [01] logged\|^tag'
	for E in /usr/sbin/e2fsck /vtmp/e2fsck.patched; do
		dd if=/tmp/crash.img of=$DEV bs=1M 2>/dev/null
		echo "--- $E ($($E -V 2>&1 | head -1))"
		$E -E journal_only -p $DEV; echo "journal_only rc=$?"
		$E -fn $DEV > /tmp/fsck.out 2>&1; echo "e2fsck -fn rc=$?"
		grep -v '^Pass\|^e2fsck 1' /tmp/fsck.out | head -4
	done
done
