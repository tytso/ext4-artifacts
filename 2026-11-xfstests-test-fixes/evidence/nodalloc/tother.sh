#!/bin/bash
# Guest script: (1) the exact reproducer quoted in the kernel patch
# description, (2) unpatched vs patched generic/563 + generic/791 on other
# file systems, to check that the test patches do not break them.
# Output: /vtmp/tother.out, /vtmp/tother.*.log
exec > /vtmp/tother.out 2>&1
uname -r
echo "===== reproducer from the kernel patch description"
mkfs.ext4 -q -F -O ^flex_bg /dev/vdc
mkdir -p /mnt/r
mount -o nodelalloc /dev/vdc /mnt/r
echo 0 > /sys/fs/ext4/vdc/mb_max_linear_groups
xfs_io -f -c "pwrite 0 16k" -c fsync /mnt/r/a > /dev/null
umount /mnt/r
debugfs -R "stat /a" /dev/vdc 2>/dev/null | sed -n '/^EXTENTS:/,$p'
[ "$1" = repro-only ] && { echo DONE; exit 0; }

summ() {
	sed 's/\r$//' $1 | grep -a -E "^BEGIN TEST|^generic/[0-9]+ |Failures:|Passed all|Ran:|Not run:|aggregate" | cut -c1-200
}
CFGS="xfs/4k xfs/1k xfs/realtime btrfs/4k ext2/default f2fs/default"
echo "===== unpatched tests: $CFGS"
FSTESTCFG="$CFGS" FSTESTSET="generic/563 generic/791" /root/runtests.sh > /vtmp/tother.unpatched.log 2>&1
summ /vtmp/tother.unpatched.log
mkdir -p /vtmp/res-other-unpatched; cp -r /results/* /vtmp/res-other-unpatched/ 2>/dev/null
find /results -name '791.*' -o -name '563.*' | xargs rm -f
echo "===== patched tests: $CFGS"
cp /vtmp/791 /vtmp/563 /root/xfstests/tests/generic/
FSTESTCFG="$CFGS" FSTESTSET="generic/563 generic/791" /root/runtests.sh > /vtmp/tother.patched.log 2>&1
summ /vtmp/tother.patched.log
mkdir -p /vtmp/res-other-patched; cp -r /results/* /vtmp/res-other-patched/ 2>/dev/null
echo DONE
