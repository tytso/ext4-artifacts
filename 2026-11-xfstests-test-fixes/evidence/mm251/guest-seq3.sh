#!/bin/bash
# guest side: run the GCE test sequence up to generic/251 on ext4/64k (check -L 4 reruns a
# failing test 4 more times), then generic/251 $1 more times, with sampling and ftrace.
cnt=${1:-5}
out=/vtmp/out; rm -rf $out; mkdir -p $out
eval "$2" > $out/pre.out 2>&1
cat /proc/sys/vm/min_free_kbytes > $out/min_free_kbytes
grep -E '^Node|^ +(min|low|high|managed) ' /proc/zoneinfo > $out/watermarks
grep MemTotal /proc/meminfo >> $out/watermarks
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
	{ echo "=== $(date +%s.%N) $(cat /results/ext4/results-64k/check.log 2>/dev/null | wc -l)"; cat /proc/buddyinfo
	  grep -E '^(compact_|allocstall|pgscan_direct|pgsteal_direct|pgscan_kswapd|pgsteal_kswapd|nr_free_pages|nr_file_pages|nr_dirty |nr_inactive_file|nr_active_file|nr_inactive_anon|nr_slab|nr_page_table_pages|nr_kernel_stack|nr_shmem |nr_mapped|pageoutrun|kcompactd)' /proc/vmstat; } >> $out/samples.log
}
(while :; do snap; sleep 2; done) &
sp=$!
FSTESTCFG="ext4/64k" FSTESTSET="$(cat /vtmp/tests.txt)" /root/runtests.sh > $out/runtests.log 2>&1
cat /proc/pagetypeinfo > $out/pagetypeinfo.after-seq
cat /proc/vmstat > $out/vmstat.after-seq
cat /proc/meminfo > $out/meminfo.after-seq
dmesg > $out/dmesg-seq.txt
cat $T/tracing_on > $out/tracing_on-seq
mkdir -p $out/res-seq; cp -r /results/ext4/results-64k/generic/251* /results/ext4/results-64k/check.log $out/res-seq/ 2>/dev/null
cat $T/trace > $out/trace-seq.txt
if [ "$cnt" -gt 0 ]; then
	echo > $T/trace; echo 1 > $T/tracing_on
	echo "=== PHASE2" >> $out/samples.log
	FSTESTCFG="ext4/64k" FSTESTSET="generic/251" FSTESTOPT="count $cnt" /root/runtests.sh > $out/runtests2.log 2>&1
	mkdir -p $out/res-ph2; cp -r /results/ext4/results-64k/generic/251* /results/ext4/results-64k/check.log $out/res-ph2/ 2>/dev/null
fi
kill $sp
cat /proc/pagetypeinfo > $out/pagetypeinfo.after
cat /proc/vmstat > $out/vmstat.after
dmesg > $out/dmesg.txt
cat $T/tracing_on > $out/tracing_on
cat $T/trace > $out/trace.txt
sync
