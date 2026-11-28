#!/bin/bash
# Guest script: run the real tests with the appliance's runtests.sh.
#   phase B: unpatched generic/791 on ext3conv with the disks marked
#            non-rotational (as on GCE) -> expected to fail like on GCE
#   phase C: patched generic/791 + generic/563 (from /vtmp) on ext3, ext3conv,
#            4k and 1k, disks still non-rotational
# Output: /vtmp/tfix.out, /vtmp/tfix.[BC].log, /vtmp/res-[BC]/
exec > /vtmp/tfix.out 2>&1
uname -r
for d in /sys/block/vd[c-f]; do
	echo "$d rotational before: $(cat $d/queue/rotational)"
	echo 0 > $d/queue/rotational
	echo "$d rotational after: $(cat $d/queue/rotational)"
done
summ() {
	sed 's/\r$//' $1 | grep -a -E "^BEGIN TEST|^generic/[0-9]+ |Failures:|Passed all|Ran:|Not run:" | cut -c1-200
}
save() {
	mkdir -p /vtmp/res-$1
	for c in ext3 ext3conv 4k 1k; do
		for f in /results/ext4/results-$c/generic/*; do
			[ -f "$f" ] && cp $f /vtmp/res-$1/$c.$(basename $f)
		done
	done
	rm -rf /results/ext4
}
echo "===== phase B: unpatched generic/791, ext3conv, non-rotational"
FSTESTCFG="ext4/ext3conv" FSTESTSET="generic/791" /root/runtests.sh > /vtmp/tfix.B.log 2>&1
summ /vtmp/tfix.B.log; save B
echo "===== phase C: patched generic/563 and generic/791"
cp /vtmp/791 /vtmp/563 /root/xfstests/tests/generic/
FSTESTCFG="ext4/ext3 ext4/ext3conv ext4/4k ext4/1k" FSTESTSET="generic/563 generic/791" /root/runtests.sh > /vtmp/tfix.C.log 2>&1
summ /vtmp/tfix.C.log; save C
echo DONE
