#!/bin/bash
# Guest script: hand-run of the allocation part of generic/791 with tracing.
# Output: /vtmp/t791.out
exec > /vtmp/t791.out 2>&1
uname -r; echo "nproc=$(nproc)"
T=/sys/kernel/tracing
M=/mnt/x791; mkdir -p $M
DEV=/dev/vdc
EXT3="-O ^extents,^flex_bg,^uninit_bg,^64bit,^metadata_csum,^huge_file,^dir_nlink,^extra_isize,^orphan_file"
EXT3CONV="-O ^flex_bg"
MO="block_validity,nodelalloc"
for e in ext4/ext4_request_blocks ext4/ext4_allocate_blocks ext4/ext4_mb_new_group_pa \
	 ext4/ext4_mb_new_inode_pa ext4/ext4_mballoc_alloc ext4/ext4_mballoc_prealloc \
	 ext4/ext4_read_block_bitmap_load sched/sched_migrate_task; do
	echo 1 > $T/events/$e/enable
done

# run <name> <mkfs opts> <mount opts> <pre-command or ""> <write command...>
run() {
	local name=$1 mk=$2 mo=$3 pre=$4; shift 4
	echo
	echo "===== $name: mkfs [$mk] mount [$mo] pre [$pre] cmd: $*"
	mke2fs -q -F -t ext4 $mk $DEV || return
	mount -t ext4 -o $mo $DEV $M || return
	# like the test: one mount/unmount cycle before the real mount
	umount $M; mount -t ext4 -o $mo $DEV $M || return
	[ -n "$pre" ] && eval "$pre"
	echo > $T/trace; echo 1 > $T/tracing_on
	"$@" > /dev/null
	echo 0 > $T/tracing_on
	xfs_io -c "fiemap -v" $M/a
	umount $M
	debugfs -R "stat /a" $DEV 2>/dev/null | sed -n '/^EXTENTS:\|^BLOCKS:/,$p'
	echo "--- trace (xfs_io lines)"
	grep -v '^#' $T/trace | grep xfs_io | cut -c1-330
}

W4="pwrite -S 0x58 0 16384"
for i in 1 2 3; do
	run "ext3 plain #$i" "$EXT3" $MO "" xfs_io -f -c "$W4" -c fsync $M/a
	run "ext3conv plain #$i" "$EXT3CONV" $MO "" xfs_io -f -c "$W4" -c fsync $M/a
done
run "ext3 pinned cpu0" "$EXT3" $MO "" taskset -c 0 xfs_io -f -c "$W4" -c fsync $M/a
run "ext3conv pinned cpu0" "$EXT3CONV" $MO "" taskset -c 0 xfs_io -f -c "$W4" -c fsync $M/a
run "ext3conv pinned cpu1" "$EXT3CONV" $MO "" taskset -c 1 xfs_io -f -c "$W4" -c fsync $M/a
PRE='taskset -c 0 xfs_io -f -c "pwrite 0 4096" -c fsync $M/w0 >/dev/null; taskset -c 1 xfs_io -f -c "pwrite 0 4096" -c fsync $M/w1 >/dev/null'
run "ext3conv prewarmed (bitmap cached, both lg PAs exist)" "$EXT3CONV" $MO "$PRE" xfs_io -f -c "$W4" -c fsync $M/a
run "ext3 prewarmed" "$EXT3" $MO "$PRE" xfs_io -f -c "$W4" -c fsync $M/a
run "ext3conv single 16k buffered write" "$EXT3CONV" $MO "" xfs_io -f -c "pwrite -S 0x58 -b 16384 0 16384" -c fsync $M/a
run "ext3 single 16k buffered write" "$EXT3" $MO "" xfs_io -f -c "pwrite -S 0x58 -b 16384 0 16384" -c fsync $M/a
run "ext3conv single 16k direct write" "$EXT3CONV" $MO "" xfs_io -f -d -c "pwrite -S 0x58 -b 16384 0 16384" -c fsync $M/a
run "ext3 single 16k direct write" "$EXT3" $MO "" xfs_io -f -d -c "pwrite -S 0x58 -b 16384 0 16384" -c fsync $M/a
run "4k default features + nodelalloc" "" $MO "" xfs_io -f -c "$W4" -c fsync $M/a
run "ext3conv features, delalloc" "$EXT3CONV" block_validity "" xfs_io -f -c "$W4" -c fsync $M/a
echo DONE
