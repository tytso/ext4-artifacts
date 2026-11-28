#!/bin/bash
# guest side: run generic/251 on ext4/64k $1 times with vmstat/buddyinfo sampling and ftrace
cnt=${1:-5}
out=/vtmp/out; rm -rf $out; mkdir -p $out
T=/sys/kernel/tracing
echo 32768 > $T/buffer_size_kb
echo 'order >= 4' > $T/events/kmem/mm_page_alloc/filter
echo 'order >= 4' > $T/events/kmem/mm_page_free/filter
echo 1 > $T/events/kmem/mm_page_free/enable
echo 'traceoff if order == 4 && pfn == 0xffffffffffffffff && (gfp_flags == 0x140cca || gfp_flags == 0x144cca)' > $T/events/kmem/mm_page_alloc/trigger 2> $out/trigger.err
echo 1 > $T/events/kmem/mm_page_alloc/enable
for e in compaction/mm_compaction_try_to_compact_pages compaction/mm_compaction_begin compaction/mm_compaction_end compaction/mm_compaction_finished compaction/mm_compaction_suitable compaction/mm_compaction_deferred compaction/mm_compaction_defer_compaction compaction/mm_compaction_migratepages kmem/mm_page_alloc_extfrag vmscan/mm_vmscan_lru_shrink_inactive vmscan/mm_vmscan_kswapd_wake vmscan/mm_vmscan_kswapd_sleep vmscan/mm_vmscan_direct_reclaim_begin vmscan/mm_vmscan_direct_reclaim_end oom/compact_retry oom/reclaim_retry_zone; do
	echo 1 > $T/events/$e/enable 2>> $out/trigger.err
done
snap() {
	{ echo "=== $(date +%s.%N)"; cat /proc/buddyinfo
	  grep -E '^(compact_|allocstall|pgscan_direct|pgsteal_direct|pgscan_kswapd|pgsteal_kswapd|nr_free_pages|nr_file_pages|nr_dirty |nr_inactive_file|nr_active_file|nr_slab|pageoutrun|kcompactd)' /proc/vmstat; } >> $out/samples.log
}
eval "$2" > $out/pre.out 2>&1
cat /proc/sys/vm/min_free_kbytes > $out/min_free_kbytes
grep -E '^Node|^ +(min|low|high) ' /proc/zoneinfo > $out/watermarks
cat /proc/pagetypeinfo > $out/pagetypeinfo.before
(while :; do snap; sleep 2; done) &
sp=$!
FSTESTCFG="ext4/64k" FSTESTSET="generic/251" FSTESTOPT="count $cnt" /root/runtests.sh > $out/runtests.log 2>&1
kill $sp
cat /proc/pagetypeinfo > $out/pagetypeinfo.after
cat /proc/vmstat > $out/vmstat.after
dmesg > $out/dmesg.txt
cat $T/tracing_on > $out/tracing_on
cat $T/trace > $out/trace.txt
cp -r /results/ext4/results-64k $out/ 2>/dev/null
sync
