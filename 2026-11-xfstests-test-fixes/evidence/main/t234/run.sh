#!/bin/bash
exec > /vtmp/out6.txt 2>&1
mke2fs -q -F -t ext4 -O quota /dev/vdc
mkdir -p /mnt/q /run/user /tmp/bin; mount -o usrquota,grpquota /dev/vdc /mnt/q
for v in orig patched; do
  echo "===== static setquota, $v, forced race, uid depends on variant"
  cp /vtmp/setquota.$v /tmp/bin/setquota
  PATH=/tmp/bin:$PATH python3 /vtmp/force.py
done
echo "===== patched: an explicitly named mount point that does not exist is still an error"
/vtmp/setquota.patched -u 12345 3 3 3 3 /mnt/does-not-exist; echo "rc=$?"
echo "===== patched: normal operation"
/vtmp/setquota.patched -u 34567 9 9 9 9 /mnt/q; echo "rc=$?"
repquota -unv /mnt/q 2>&1 | grep '^#'
umount /mnt/q
echo DONE
