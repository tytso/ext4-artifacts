#!/bin/bash
# Manual generic/757 sequence (dm-log-writes, no dm-thin; the replay device is
# zeroed before every replay instead).
# usage: m757.sh <tag> [mkfs options]
TAG=${1:-x}; shift
MKFS_OPTS=${*:-"-O inline_data,fast_commit"}
exec > /vtmp/757-$TAG.out 2>&1
export PATH=$PATH:/root/xfstests/bin
DATA=/dev/vdc; LOG=/dev/vde; REPLAY=/dev/vdd
MNT=/mnt/scratch; mkdir -p $MNT
RL=/root/xfstests/src/log-writes/replay-log
SECT=4194304	# 2 GiB
uname -r; e2fsck -V 2>&1 | head -1
dd if=/dev/zero of=$DATA bs=1M count=2048 oflag=direct 2>/dev/null
dmsetup create lw --table "0 $SECT log-writes $DATA $LOG" || exit 1
mke2fs -F -q -t ext4 $MKFS_OPTS /dev/mapper/lw
dmsetup message lw 0 mark mkfs
mount -t ext4 -o block_validity /dev/mapper/lw $MNT || exit 1
cat > /tmp/fio.cfg <<EOC
[global]
iodepth=128
direct=1
ioengine=libaio
rw=randwrite
runtime=1s
[job0]
rw=randwrite
filename=$MNT/file
size=1g
fdatasync=1
EOC
fio /tmp/fio.cfg > /vtmp/757-$TAG.fio 2>&1
grep -h . /proc/fs/ext4/dm-*/fc_info | head -4
umount $MNT
dmsetup remove lw
prev=$($RL --find --log $LOG --end-mark mkfs); prev=${prev%%@*}
echo "mkfs mark at entry $prev"
replay() {
	dd if=/dev/zero of=$REPLAY bs=1M count=2048 oflag=direct 2>/dev/null
	$RL -vv --log $LOG --replay $REPLAY --limit $(($1 + 1)) > /vtmp/757-$TAG.replay 2>&1
}
sbdump() { dd if=$REPLAY bs=1024 skip=1 count=1 2>/dev/null | xxd > $1; }
cur=$($RL --find --log $LOG --next-fua --start-entry $prev); cur=${cur%%@*}
n=0
while [ -n "$cur" ]; do
	n=$((n+1))
	replay $cur
	e2fsck -E journal_only -p $REPLAY > /tmp/jo.out 2>&1; rc1=$?
	fsck -t ext4 -nf $REPLAY > /tmp/fsck.out 2>&1; rc2=$?
	echo "FUA point $n: entry $cur: journal_only rc=$rc1 fsck-nf rc=$rc2 [$(tail -3 /vtmp/757-$TAG.replay | grep -o 'sector.*' | tr '\n' ';')]"
	if [ $rc2 -ne 0 ]; then
		echo "=== FAIL at entry $cur ==="
		cat /tmp/jo.out; head -30 /tmp/fsck.out
		sbdump /vtmp/757-$TAG.sb-after-e2fsck
		# pristine crash image again
		replay $cur
		sbdump /vtmp/757-$TAG.sb-before
		dd if=$REPLAY of=/vtmp/757-$TAG.img bs=1M count=2048 conv=sparse 2>/dev/null
		dumpe2fs -h $REPLAY > /vtmp/757-$TAG.dumpe2fs 2>&1
		debugfs -R "logdump -a" $REPLAY > /vtmp/757-$TAG.logdump 2>&1
		debugfs -R "logdump -b 0 -c" $REPLAY > /vtmp/757-$TAG.logdump-b0 2>&1
		echo "--- e2fsck -fn without journal replay:"; e2fsck -fn $REPLAY 2>&1 | head -20
		echo "--- kernel replay:"
		dmesg -C
		mount -t ext4 -o block_validity $REPLAY $MNT; echo "kernel mount rc=$?"
		ls -la $MNT; umount $MNT
		dmesg | tail -5
		e2fsck -fn $REPLAY; echo "e2fsck -fn after kernel replay rc=$?"
		break
	fi
	cur=$($RL --find --log $LOG --next-fua --start-entry $(($cur + 1))); cur=${cur%%@*}
done
echo "done after $n FUA points"
