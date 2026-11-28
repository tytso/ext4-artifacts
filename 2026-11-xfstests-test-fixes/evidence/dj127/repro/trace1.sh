#!/bin/bash
# repro1 "bug" variant with tracing around truncate + collapse
DEV=${1:-/dev/vdc}
MNT=/mnt/dj; T=/sys/kernel/tracing
mkdir -p $MNT; umount $MNT 2>/dev/null
mke2fs -q -F -t ext4 -b 4096 $DEV
mount -t ext4 -o block_validity,data=journal $DEV $MNT || exit 1
f=$MNT/f
echo 0 > $T/tracing_on; echo > $T/trace; echo 20000 > $T/buffer_size_kb
for e in jbd2/jbd2_handle_start jbd2/jbd2_start_commit jbd2/jbd2_end_commit \
	ext4/ext4_truncate_enter ext4/ext4_truncate_exit ext4/ext4_block_zero_eof \
	ext4/ext4_collapse_range ext4/ext4_writepages ext4/ext4_writepages_result \
	ext4/ext4_journalled_invalidate_folio ext4/ext4_journalled_write_end \
	ext4/ext4_sync_file_enter block/block_rq_issue; do
	echo 1 > $T/events/$e/enable || echo "no event $e"
done
grep -E '^(journal_unmap_buffer|__dispose_buffer|jbd2_journal_invalidate_folio|jbd2_complete_transaction|jbd2_log_start_commit|__jbd2_journal_file_buffer|ext4_bio_write_folio|jbd2_journal_get_write_access|jbd2_journal_dirty_metadata|__jbd2_journal_temp_unlink_buffer|ext4_fc_commit)( |$)' $T/available_filter_functions | awk '{print $1}' > /tmp/funcs
cat /tmp/funcs | tr '\n' ' '; echo
cat /tmp/funcs > $T/set_ftrace_filter
echo function > $T/current_tracer
xfs_io -f -c "pwrite -q -S 0x11 0 6000" $f
sync
xfs_io -c "pwrite -q -S 0x22 4096 1904" $f
xfs_io -f -c "pwrite -q 0 4096" -c fsync $MNT/other
echo "inode of f: $(stat -c %i $f)  other: $(stat -c %i $MNT/other)"
echo 1 > $T/tracing_on
echo "=== truncate 6000" > $T/trace_marker
xfs_io -c "truncate 6000" $f
echo "=== fcollapse 0 4096" > $T/trace_marker
xfs_io -c "fcollapse 0 4096" $f
echo "=== read" > $T/trace_marker
got=$(od -A n -t x1 -N 4 $f | tr -d ' ')
echo 0 > $T/tracing_on
echo "first bytes after collapse: $got (expect 22222222)"
cat $T/trace > /vtmp/trace1.txt
echo nop > $T/current_tracer
umount $MNT
