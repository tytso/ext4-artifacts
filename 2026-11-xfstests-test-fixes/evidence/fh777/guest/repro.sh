#!/bin/bash
# Minimal reproducer for generic/777 on ext4 inline_data; run inside the
# kvm-xfstests shell VM.  Output goes to /vtmp/repro.out.
exec > /vtmp/repro.out 2>&1
uname -r
OBH=/root/xfstests/src/open_by_handle
DEV=/dev/vdc
MNT=/mnt/t
T=/sys/kernel/tracing
mkdir -p $MNT
echo 20000 > $T/buffer_size_kb
cyc() { umount $MNT; mount -t ext4 $DEV $MNT; }
run() {
	echo "=== $1: mke2fs -O $2"
	mke2fs -q -F -t ext4 -O "$2" $DEV
	mount -t ext4 $DEV $MNT
	mkdir -p $MNT/A/testdir $MNT/B/testdir
	# pad B so that it is converted from an inline to a block directory
	for i in $(seq 1 20); do touch $MNT/B/pad$i; done
	$OBH -N -cwp -o /tmp/hA $MNT/A/testdir 10
	$OBH -N -cwp -o /tmp/hB $MNT/B/testdir 10
	# non-connectable handles as used by generic/477
	$OBH -cwp -o /tmp/hA477 $MNT/A/testdir 10
	ls -id $MNT $MNT/A $MNT/A/testdir $MNT/B $MNT/B/testdir
	lsattr -d $MNT $MNT/A $MNT/A/testdir $MNT/B $MNT/B/testdir
	cyc
	echo "--- decode A, connectable (grandparent A is small)"
	echo "FH777 marker: $1 decode A" > $T/trace_marker
	if [ "$1" = inline_data ] && [ -n "$FGRAPH" ]; then
		echo exportfs_decode_fh_raw > $T/set_graph_function
		echo function_graph > $T/current_tracer
	fi
	$OBH -rp -i /tmp/hA $MNT 10; echo "exit=$?"
	if [ "$1" = inline_data ] && [ -n "$FGRAPH" ]; then
		echo nop > $T/current_tracer
		cat $T/trace > /vtmp/fgraph.txt
	fi
	cyc
	echo "--- decode B, connectable (grandparent B padded to 21 entries)"
	echo "FH777 marker: $1 decode B" > $T/trace_marker
	$OBH -rp -i /tmp/hB $MNT 10; echo "exit=$?"
	cyc
	echo "--- decode A, non-connectable handles (generic/477 style)"
	echo "FH777 marker: $1 decode A477" > $T/trace_marker
	$OBH -rp -i /tmp/hA477 $MNT 10; echo "exit=$?"
	umount $MNT
}
run plain "^inline_data,^fast_commit"
run fast_commit "^inline_data,fast_commit"
run inline_data "inline_data,^fast_commit"
grep FH777 $T/trace > /vtmp/trace-repro.txt
dmesg | tail -30 > /vtmp/dmesg-tail.txt
