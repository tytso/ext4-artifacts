#!/bin/bash
# trace which EOF-zeroing happens for collapse / insert / truncate-up on ext4 dax
exec > /vtmp/trace.out 2>&1
uname -r
T=/sys/kernel/tracing
mkdir -p /mnt/t
mkfs.ext4 -q -F -b 4096 /dev/pmem0 > /dev/null
mount -o block_validity,dax /dev/pmem0 /mnt/t
for e in ext4_collapse_range ext4_insert_range ext4_block_zero_eof ext4_truncate_enter; do
	echo 1 > $T/events/ext4/$e/enable
done
one() {
	local name=$1; shift
	xfs_io -f -c "pwrite -q -S 0x41 0 0x8100" -c "fsync" /mnt/t/$name
	echo > $T/trace
	echo "--- $name: $*"
	xfs_io -c "mmap -rw 0x8000 0x1000" -c "mwrite -S 0x58 0x8100 0xf00" -c "munmap" "$@" /mnt/t/$name
	grep -v '^#' $T/trace | sed 's/^ *//'
}
one collapse -c "fcollapse 0x2000 0x1000" -c "mmap -r 0x7000 0x1000" -c "mread -v 0x70f8 0x10"
one insert   -c "finsert 0x2000 0x1000"   -c "mmap -r 0x9000 0x1000" -c "mread -v 0x90f8 0x10"
one truncup  -c "truncate 0x8800"         -c "mmap -r 0x8000 0x1000" -c "mread -v 0x80f8 0x10"
umount /mnt/t
