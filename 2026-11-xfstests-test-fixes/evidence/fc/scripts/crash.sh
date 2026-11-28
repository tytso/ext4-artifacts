#!/bin/bash
# Crash-consistency harness: mkfs, mount over dm-flakey, run a workload,
# drop writes + umount (simulated power failure), then let the kernel replay.
# usage: crash.sh <outfile-tag> <mkfs-opts> ; scenarios are built in.
TAG=$1; MKFS_OPTS=${2:-"-O fast_commit"}
exec > /vtmp/crash-$TAG.out 2>&1
export PATH=$PATH:/root/xfstests/bin
DEV=/dev/vdc; MNT=/mnt/scratch; mkdir -p $MNT
uname -r
run() {
	local name=$1; shift
	echo "=================== scenario $name: $*"
	mke2fs -F -q -t ext4 $MKFS_OPTS $DEV 300M
	local SZ=$(blockdev --getsz $DEV)
	dmsetup create flk --table "0 $SZ flakey $DEV 0 180 0"
	mount -t ext4 -o block_validity /dev/mapper/flk $MNT
	mkdir $MNT/testdir
	sync
	(cd $MNT/testdir && eval "$@")
	grep -h 'commits\|ineligible$\|numblks' /proc/fs/ext4/dm-*/fc_info | tr '\n' ' '; echo
	dmsetup suspend --nolockfs flk
	dmsetup load flk --table "0 $SZ flakey $DEV 0 0 180 1 drop_writes"
	dmsetup resume flk
	pkill python3; sleep 0.3
	umount $MNT
	dmsetup remove flk
	debugfs -R "logdump -a" $DEV 2>&1 | sed -n '/Fast Commit Area/,$p'
	dmesg -C
	mount -t ext4 -o block_validity $DEV $MNT; rc=$?
	echo "kernel mount rc=$rc"
	dmesg | grep -v 'mounted filesystem\|unmounting' | cut -c1-200
	if [ $rc = 0 ]; then
		ls -la $MNT/testdir
		umount $MNT
		e2fsck -fn $DEV > /tmp/fsck.out 2>&1; echo "e2fsck -fn rc=$?"
		grep -v '^Pass\|^e2fsck 1' /tmp/fsck.out | head -12
	fi
}
run 764 "/root/xfstests/src/multi_open_unlink -f foo -F -S -n 1 -s 0"
run 509-tmpfile "xfs_io -T -c 'pwrite -S 0xab 0 64k' -c fsync ."
run tmpfile-sync-write-fsync "python3 -c 'import os; fd=os.open(\".\",os.O_TMPFILE|os.O_RDWR,0o600); os.write(fd,b\"x\"*8192); os.sync(); os.pwrite(fd,b\"y\"*4096,16384); os.fsync(fd)'"
run create-unlink-fsync "python3 -c 'import os; fd=os.open(\"f\",os.O_RDWR|os.O_CREAT); os.write(fd,b\"x\"*8192); os.unlink(\"f\"); os.fsync(fd)'"
run create-sync-unlink-sync-write-fsync "python3 -c 'import os; fd=os.open(\"f\",os.O_RDWR|os.O_CREAT); os.write(fd,b\"x\"*8192); os.sync(); os.unlink(\"f\"); os.sync(); os.pwrite(fd,b\"y\"*4096,16384); os.fsync(fd)'"
run create-sync-unlink-fsync-keepopen "python3 -c 'import os,time; fd=os.open(\"f\",os.O_RDWR|os.O_CREAT); os.write(fd,b\"x\"*8192); os.sync(); os.unlink(\"f\"); os.fsync(fd); time.sleep(600)' & sleep 2"
run link2-unlink1-fsync "python3 -c 'import os; fd=os.open(\"f\",os.O_RDWR|os.O_CREAT); os.write(fd,b\"x\"*8192); os.link(\"f\",\"g\"); os.sync(); os.unlink(\"f\"); os.fsync(fd)'"
run create-fsync-unlink-fsync "python3 -c 'import os; fd=os.open(\"f\",os.O_RDWR|os.O_CREAT); os.write(fd,b\"x\"*8192); os.fsync(fd); os.unlink(\"f\"); os.fsync(fd)'"
run rename-over-open-fsync-victim "python3 -c 'import os; fd=os.open(\"f\",os.O_RDWR|os.O_CREAT); os.write(fd,b\"x\"*8192); g=os.open(\"g\",os.O_RDWR|os.O_CREAT); os.write(g,b\"z\"*100); os.sync(); os.rename(\"g\",\"f\"); os.fsync(fd)'"
run create-unlink-fsync-other "python3 -c 'import os; o=os.open(\"other\",os.O_RDWR|os.O_CREAT); os.sync(); fd=os.open(\"f\",os.O_RDWR|os.O_CREAT); os.write(fd,b\"x\"*8192); os.unlink(\"f\"); os.write(o,b\"q\"*5000); os.fsync(o)'"
run tmpfile-linkat-fsync "python3 -c 'import os; fd=os.open(\".\",os.O_TMPFILE|os.O_RDWR,0o600); os.write(fd,b\"x\"*8192); os.sync(); os.link(\"/proc/self/fd/%d\"%fd,\"linked\",follow_symlinks=True); os.fsync(fd)'"
run plain-create-write-fsync "python3 -c 'import os; fd=os.open(\"f\",os.O_RDWR|os.O_CREAT); os.write(fd,b\"x\"*8192); os.fsync(fd)'"
