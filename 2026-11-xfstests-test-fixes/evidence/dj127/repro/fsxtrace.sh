#!/bin/bash
# Run the generic/127 fsx mix on a data=journal fs with tracing; stop the
# trace at the first fsx failure and save the relevant part.
exec > /vtmp/fsxtrace.out 2>&1
DEV=/dev/vdc; MNT=/mnt/dj; T=/sys/kernel/tracing; FSX=/root/xfstests/ltp/fsx
mkdir -p $MNT; mke2fs -q -F -t ext4 -b 4096 $DEV
mount -t ext4 -o block_validity,data=journal $DEV $MNT || exit 1
uname -r
echo 0 > $T/tracing_on; echo > $T/trace; echo 400000 > $T/buffer_size_kb
for e in jbd2/jbd2_handle_start jbd2/jbd2_start_commit jbd2/jbd2_commit_locking jbd2/jbd2_end_commit \
	ext4/ext4_truncate_enter ext4/ext4_truncate_exit ext4/ext4_block_zero_eof \
	ext4/ext4_collapse_range ext4/ext4_insert_range ext4/ext4_writepages \
	ext4/ext4_journalled_invalidate_folio ext4/ext4_sync_file_enter \
	syscalls/sys_enter_ftruncate syscalls/sys_exit_ftruncate syscalls/sys_enter_fallocate syscalls/sys_exit_fallocate; do
	echo 1 > $T/events/$e/enable || echo "no event $e"
done
grep -E '^(__dispose_buffer|jbd2_log_start_commit|jbd2__journal_restart|jbd2_complete_transaction|jbd2_journal_force_commit|jbd2_log_wait_commit)( |$)' $T/available_filter_functions | awk '{print $1}' > $T/set_ftrace_filter
cat $T/set_ftrace_filter | tr '\n' ' '; echo
echo function > $T/current_tracer
A="-q -l 262144 -o 65536 -S 191110531 -N 100000"
dd if=/dev/zero of=$MNT/fsx_lite_nommap bs=262144 count=1 2>/dev/null
dd if=/dev/zero of=$MNT/fsx_lite_mmap bs=262144 count=1 2>/dev/null
rm -f /tmp/failed
run() { name=$1; shift; ( $FSX "$@" $MNT/$name > /tmp/out.$name 2>&1 || { echo 0 > $T/tracing_on; echo $name >> /tmp/failed; } ) & }
echo 1 > $T/tracing_on
run fsx_lite_nommap $A -L -R -W
run fsx_lite_mmap $A -L
run fsx_std_nommap $A -R -W
run fsx_std_mmap $A
run fsx_std_nommap_flush -f $A -R -W
run fsx_std_mmap_flush -f $A
for i in $(seq 1 600); do [ -s /tmp/failed ] && break; pgrep -x fsx > /dev/null || break; sleep 0.5; done
echo 0 > $T/tracing_on
pkill -x fsx; sleep 1
echo "failed: $(cat /tmp/failed 2>/dev/null | tr '\n' ' ')"
name=$(head -1 /tmp/failed 2>/dev/null)
if [ -n "$name" ]; then
	ino=$(stat -c %i $MNT/$name)
	echo "name=$name ino=$ino"
	cp /tmp/out.$name /vtmp/fsx-fail.out
	cat $T/trace > /tmp/trace.txt
	wc -l /tmp/trace.txt
	pid=$(grep -m1 "ino $ino " /tmp/trace.txt | sed -E 's/^ *[^ ]*-([0-9]+) .*/\1/')
	echo "pid=$pid"
	grep -E "fsx-$pid |jbd2/|ino $ino " /tmp/trace.txt | tail -60000 > /vtmp/trace-fsx.txt
	wc -l /vtmp/trace-fsx.txt
fi
echo nop > $T/current_tracer
umount $MNT
