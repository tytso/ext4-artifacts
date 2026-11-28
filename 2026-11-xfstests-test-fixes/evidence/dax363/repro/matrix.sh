#!/bin/bash
# Run eofz on: ext4 DAX, ext4 on pmem without dax, ext4 on virtio (4k),
# xfs DAX.  Results go to /vtmp/matrix.out
exec > /vtmp/matrix.out 2>&1
uname -r
ls -l /dev/pmem*
mkdir -p /mnt/t
run() {
	local label="$1" mkfs="$2" dev="$3" opts="$4"
	echo "=== $label: $mkfs $dev; mount $opts"
	udevadm settle 2> /dev/null
	$mkfs $dev > /dev/null || { sleep 2; $mkfs $dev > /dev/null; } || { echo "mkfs failed"; return; }
	mount $opts $dev /mnt/t || { echo "mount failed"; return; }
	grep " /mnt/t " /proc/mounts
	/vtmp/eofz /mnt/t
	echo "eofz exit status $?"
	echo "--- strict (-s): pollute to end of page even when extending"
	/vtmp/eofz -s /mnt/t | grep -v ' ok '
	umount /mnt/t
}
run "ext4 dax"        "mkfs.ext4 -q -F -b 4096" /dev/pmem0 "-o block_validity,dax"
run "ext4 pmem nodax" "mkfs.ext4 -q -F -b 4096" /dev/pmem0 "-o block_validity"
run "ext4 virtio 4k"  "mkfs.ext4 -q -F -b 4096" /dev/vdc   "-o block_validity"
run "xfs dax"         "mkfs.xfs -q -f"          /dev/pmem1 "-o dax"
run "xfs nodax"       "mkfs.xfs -q -f"          /dev/vdc   ""

echo "=== xfs_io one-liners on ext4 dax"
mkfs.ext4 -q -F -b 4096 /dev/pmem0 > /dev/null 2>&1
mount -o block_validity,dax /dev/pmem0 /mnt/t
echo "--- collapse: expect zeroes from 0x7100 to 0x7fff"
xfs_io -f -c "pwrite -q -S 0x41 0 0x8100" -c "fsync" \
	-c "mmap -rw 0x8000 0x1000" -c "mwrite -S 0x58 0x8100 0xf00" -c "munmap" \
	-c "fcollapse 0x2000 0x1000" \
	-c "mmap -r 0x7000 0x1000" -c "mread -v 0x70f0 0x30" /mnt/t/c
echo "--- insert: expect zeroes from 0x9100 to 0x9fff"
xfs_io -f -c "pwrite -q -S 0x41 0 0x8100" -c "fsync" \
	-c "mmap -rw 0x8000 0x1000" -c "mwrite -S 0x58 0x8100 0xf00" -c "munmap" \
	-c "finsert 0x2000 0x1000" \
	-c "mmap -r 0x9000 0x1000" -c "mread -v 0x90f0 0x30" /mnt/t/i
echo "--- truncate up after pollution (control): expect zeroes from 0x8100"
xfs_io -f -c "pwrite -q -S 0x41 0 0x8100" -c "fsync" \
	-c "mmap -rw 0x8000 0x1000" -c "mwrite -S 0x58 0x8100 0xf00" -c "munmap" \
	-c "truncate 0x8800" \
	-c "mmap -r 0x8000 0x1000" -c "mread -v 0x80f0 0x30" /mnt/t/t
umount /mnt/t
echo "=== dmesg tail"
dmesg | tail -15
sync
