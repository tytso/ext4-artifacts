#!/bin/bash
# Guest script, second round: prove the mechanism behind the generic/791
# allocation pattern.  Output: /vtmp/t791b.out
exec > /vtmp/t791b.out 2>&1
uname -r; echo "nproc=$(nproc)"
T=/sys/kernel/tracing
M=/mnt/x791; mkdir -p $M
DEV=/dev/vdc
EXT3="-O ^extents,^flex_bg,^uninit_bg,^64bit,^metadata_csum,^huge_file,^dir_nlink,^extra_isize,^orphan_file"
EXT3CONV="-O ^flex_bg"
MO="block_validity,nodelalloc"
for e in ext4/ext4_request_blocks ext4/ext4_allocate_blocks ext4/ext4_mb_new_group_pa \
	 ext4/ext4_mb_new_inode_pa ext4/ext4_mballoc_alloc ext4/ext4_mballoc_prealloc; do
	echo 1 > $T/events/$e/enable
done
echo "vdc rotational=$(cat /sys/block/vdc/queue/rotational)"

# run <name> <mkfs opts> <mount opts> <pre-command or ""> <write command...>
run() {
	local name=$1 mk=$2 mo=$3 pre=$4; shift 4
	echo
	echo "===== $name: mkfs [$mk] mount [$mo] pre [$pre] cmd: $*"
	mke2fs -q -F -t ext4 $mk $DEV || return
	echo "group 0 free blocks per dumpe2fs: $(dumpe2fs $DEV 2>/dev/null | sed -n '/^Group 0:/,/^Group 1:/p' | grep 'Free blocks:')"
	mount -t ext4 -o $mo $DEV $M || return
	umount $M; mount -t ext4 -o $mo $DEV $M || return
	[ -n "$pre" ] && eval "$pre"
	echo "mb_max_linear_groups=$(cat /sys/fs/ext4/vdc/mb_max_linear_groups) mb_group_prealloc=$(cat /sys/fs/ext4/vdc/mb_group_prealloc)"
	echo > $T/trace; echo 1 > $T/tracing_on
	"$@" > /dev/null
	echo 0 > $T/tracing_on
	xfs_io -c "fiemap -v" $M/a
	echo "ranged fiemap of the third block:"; xfs_io -c "fiemap -v 8192 4096" $M/a
	umount $M
	debugfs -R "stat /a" $DEV 2>/dev/null | sed -n '/^EXTENTS:\|^BLOCKS:/,$p'
	echo "--- trace"
	grep -v '^#' $T/trace | grep xfs_io | sed -e 's/dev 253,32 //' -e 's/ lleft.*//' | cut -c1-330
}

W4="pwrite -S 0x58 0 16384"
L0='echo 0 > /sys/fs/ext4/vdc/mb_max_linear_groups'
INIT='cat /proc/fs/ext4/vdc/mb_groups > /dev/null'
run "ext3 plain" "$EXT3" $MO "" xfs_io -f -c "$W4" -c fsync $M/a
run "ext3conv plain" "$EXT3CONV" $MO "" xfs_io -f -c "$W4" -c fsync $M/a
run "ext3conv, mb_max_linear_groups=0 (as on a non-rotational device)" "$EXT3CONV" $MO "$L0" xfs_io -f -c "$W4" -c fsync $M/a
run "ext3, all buddies initialised first (read mb_groups)" "$EXT3" $MO "$INIT" xfs_io -f -c "$W4" -c fsync $M/a
run "ext3conv, linear=0, all buddies initialised first" "$EXT3CONV" $MO "$L0; $INIT" xfs_io -f -c "$W4" -c fsync $M/a
run "ext3 features, delalloc" "$EXT3" block_validity "" xfs_io -f -c "$W4" -c fsync $M/a
run "ext3conv features, delalloc, linear=0" "$EXT3CONV" block_validity "$L0" xfs_io -f -c "$W4" -c fsync $M/a
run "4k default (flex_bg) + nodelalloc, linear=0" "" $MO "$L0" xfs_io -f -c "$W4" -c fsync $M/a
echo DONE
