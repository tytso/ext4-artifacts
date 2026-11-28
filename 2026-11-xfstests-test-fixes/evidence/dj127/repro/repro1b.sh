#!/bin/bash
# Deterministic reproducer attempt for generic/127 data=journal corruption.
# usage: repro1.sh <dev> <variant>   variant: bug | control
DEV=${1:-/dev/vdc}
MNT=/mnt/dj
mkdir -p $MNT
umount $MNT 2>/dev/null
mke2fs -q -F -t ext4 -b ${BS:-4096} $DEV
mount -t ext4 -o block_validity,data=journal $DEV $MNT || exit 1
f=$MNT/f
run() {
	variant=$1
	rm -f $f $MNT/other
	# old contents (0x11) reach the final on-disk location
	xfs_io -f -c "pwrite -q -S 0x11 0 6000" $f
	sync
	# new contents (0x22) of block 1, journalled in the running transaction
	xfs_io -c "pwrite -q -S 0x22 4096 1904" $f
	# commit that transaction through another file; block 1 of $f is now
	# committed in the journal but not yet checkpointed
	xfs_io -f -c "pwrite -q 0 4096" -c fsync $MNT/other
	if [ $variant = bug ]; then
		# truncate to the current size: ext4_truncate() zeroes the tail
		# of the EOF block through the journal in a new transaction
		xfs_io -c "truncate 6000" $f
	fi
	# collapse block 0: writes+drops the page cache, block 1 becomes block 0
	xfs_io -c "fcollapse 0 4096" $f
	got=$(od -A n -t x1 -j ${OFF:-0} -N 4 $f | tr -d ' ')
	echo "variant=$variant first bytes after collapse: $got (expect 22222222)"
	sync
	echo 3 > /proc/sys/vm/drop_caches
	got2=$(od -A n -t x1 -j ${OFF:-0} -N 4 $f | tr -d ' ')
	echo "variant=$variant after sync+drop_caches: $got2"
}
uname -r; echo "blocksize=${BS:-4096} check offset=${OFF:-0}"
run control
run bug
run control
run bug
umount $MNT
