#!/bin/bash
# Guest script: broader run of the patched generic/563 + generic/791 (taken
# from /vtmp) with the disks marked non-rotational (as on GCE).
# Output: /vtmp/tfix2.out, /vtmp/tfix2.*.log
exec > /vtmp/tfix2.out 2>&1
uname -r
for d in /sys/block/vd[c-f]; do echo 0 > $d/queue/rotational; done
echo "rotational: $(cat /sys/block/vd[c-f]/queue/rotational | tr '\n' ' ')"
summ() {
	sed 's/\r$//' $1 | grep -a -E "^BEGIN TEST|^generic/[0-9]+ |Failures:|Passed all|Ran:|Not run:|aggregate" | cut -c1-200
}
if [ "$1" != unpatched ]; then
	cp /vtmp/791 /vtmp/563 /root/xfstests/tests/generic/
	echo "using patched tests"
else
	echo "using unpatched tests"
fi
echo "===== all configs, once"
FSTESTCFG="ext4/4k ext4/1k ext4/ext3 ext4/encrypt ext4/nojournal ext4/ext3conv ext4/adv ext4/dioread_nolock ext4/data_journal ext4/bigalloc_4k ext4/bigalloc_1k" \
	FSTESTSET="generic/563 generic/791" /root/runtests.sh > /vtmp/tfix2.all.log 2>&1
summ /vtmp/tfix2.all.log
mkdir -p /vtmp/res2; cp -r /results/ext4 /vtmp/res2/ 2>/dev/null
for i in 1 2 3 4; do
	echo "===== ext3 + ext3conv, extra run $i"
	FSTESTCFG="ext4/ext3 ext4/ext3conv" FSTESTSET="generic/563 generic/791" /root/runtests.sh > /vtmp/tfix2.rep$i.log 2>&1
	summ /vtmp/tfix2.rep$i.log
done
echo DONE
