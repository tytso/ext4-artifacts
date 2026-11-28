#!/bin/bash
# guest side: min-order page cache allocation stress on a 64k ext4 (bs > ps).
# usage: guest-stress.sh <seconds> <pre-command> <tag>
secs=${1:-120}; tag=${3:-run}
out=/vtmp/stress-$tag; rm -rf $out; mkdir -p $out
eval "$2" > $out/pre.out 2>&1
cat /proc/sys/vm/min_free_kbytes > $out/min_free_kbytes
if [ -n "$TRACE" ]; then
	T=/sys/kernel/tracing
	echo 32768 > $T/buffer_size_kb
	echo 'order >= 4' > $T/events/kmem/mm_page_alloc/filter
	echo 'order >= 4' > $T/events/kmem/mm_page_free/filter
	echo 1 > $T/events/kmem/mm_page_free/enable
	echo 'traceoff if order == 4 && pfn == 0xffffffffffffffff && (gfp_flags == 0x140cca || gfp_flags == 0x144cca)' > $T/events/kmem/mm_page_alloc/trigger
	echo 1 > $T/events/kmem/mm_page_alloc/enable
	for e in compaction/mm_compaction_try_to_compact_pages compaction/mm_compaction_begin compaction/mm_compaction_end compaction/mm_compaction_suitable compaction/mm_compaction_deferred compaction/mm_compaction_migratepages kmem/mm_page_alloc_extfrag vmscan/mm_vmscan_lru_shrink_inactive vmscan/mm_vmscan_kswapd_wake vmscan/mm_vmscan_kswapd_sleep vmscan/mm_vmscan_direct_reclaim_begin vmscan/mm_vmscan_direct_reclaim_end oom/compact_retry oom/reclaim_retry_zone; do
		echo 1 > $T/events/$e/enable
	done
	echo 1 > $T/tracing_on
fi
mkfs.ext4 -q -F -b 65536 /dev/vdc > $out/mkfs.out 2>&1
mkdir -p /mnt/s && mount -o block_validity /dev/vdc /mnt/s || exit 1
cd /mnt/s
end=$(( $(date +%s) + secs ))
# readers: read the holes of big sparse files (pure page cache allocation, no I/O)
for i in 1 2 3; do
	truncate -s 6G sparse$i
	( n=0; f=0
	  while [ $(date +%s) -lt $end ]; do
		n=$((n+1))
		dd if=sparse$i of=/dev/null bs=32k 2>> $out/rd$i.err || f=$((f+1))
	  done; echo "reader$i passes=$n failed=$f" >> $out/summary ) &
done
# writers: buffered writes
for i in 1 2; do
	( n=0; f=0
	  while [ $(date +%s) -lt $end ]; do
		n=$((n+1))
		dd if=/dev/zero of=w$i bs=64k count=8000 2>> $out/wr$i.err || f=$((f+1))
		rm -f w$i
	  done; echo "writer$i passes=$n failed=$f" >> $out/summary ) &
done
# order-0 churn: fork/exec and 4k page cache of the root fs
( while [ $(date +%s) -lt $end ]; do
	find /root/xfstests /usr/lib -xdev -type f -print0 2>/dev/null | xargs -0 md5sum > /dev/null 2>&1
  done ) &
wait
cd /; umount /mnt/s
dmesg > $out/dmesg.txt
if [ -n "$TRACE" ]; then
	cat /sys/kernel/tracing/tracing_on > $out/tracing_on
	tail -n 20000 /sys/kernel/tracing/trace > $out/trace-tail.txt
	echo 0 > /sys/kernel/tracing/events/enable
fi
cat /proc/vmstat > $out/vmstat
{ echo "min_free_kbytes=$(cat $out/min_free_kbytes) secs=$secs kernel=$(uname -v)"
  echo "read ENOMEM lines: $(cat $out/rd*.err | grep -c 'Cannot allocate')"
  echo "write ENOMEM lines: $(cat $out/wr*.err | grep -c 'Cannot allocate')"
  echo "other dd errors: $(cat $out/rd*.err $out/wr*.err | grep -v 'records\|copied\|Cannot allocate' | sort | uniq -c | head -5)"
  echo "page allocation failure reports (rate limited): $(grep -c 'page allocation failure' $out/dmesg.txt)"
  grep 'page allocation failure' $out/dmesg.txt | sed 's/.*\] //; s/, nodemask.*//' | sort | uniq -c
  grep -E '^(allocstall_normal|allocstall_movable|compact_stall|compact_fail|compact_success|pgsteal_direct|pgsteal_kswapd) ' $out/vmstat | tr '\n' ' '; echo
} >> $out/summary
sync
