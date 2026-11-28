#!/bin/bash
# Nested inline directories + rename of an inline directory to a new parent.
exec > /vtmp/deep.out 2>&1
uname -r
DEV=/dev/vdc; MNT=/mnt/t
mkdir -p $MNT
mke2fs -q -F -t ext4 -O inline_data,fast_commit $DEV
mount -t ext4 $DEV $MNT
mkdir -p $MNT/d1/d2/d3/d4 $MNT/x/y
echo hello > $MNT/d1/d2/d3/d4/file
lsattr -d $MNT/d1 $MNT/d1/d2 $MNT/d1/d2/d3 $MNT/d1/d2/d3/d4 $MNT/x $MNT/x/y
python3 /vtmp/fh.py encode /tmp/h1 $MNT/d1/d2/d3/d4 $MNT/d1/d2/d3 $MNT/d1/d2 $MNT/d1
umount $MNT; mount -t ext4 $DEV $MNT
echo "--- after cycle mount (expect the original paths)"
python3 /vtmp/fh.py decode /tmp/h1 $MNT
mv $MNT/d1/d2/d3 $MNT/x/y/d3
umount $MNT; mount -t ext4 $DEV $MNT
echo "--- after mv d1/d2/d3 x/y/d3 + cycle mount (expect x/y/d3/d4, x/y/d3, d1/d2, d1)"
python3 /vtmp/fh.py decode /tmp/h1 $MNT
umount $MNT
e2fsck -fn $DEV 2>&1 | tail -3
dmesg | grep -E 'EXT4-fs (error|warning)|BUG:|WARNING:' | head
