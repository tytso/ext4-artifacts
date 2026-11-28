#!/bin/bash
# Guest script: hand-run of the "write -> read/write" phase of generic/563,
# tracing every read bio queued to the loop device while cgroup A overwrites
# the file.  Output: /vtmp/t563.out
exec > /vtmp/t563.out 2>&1
uname -r
T=/sys/kernel/tracing
M=/mnt/x563; mkdir -p $M
CG=/sys/fs/cgroup
EXT3="-O ^extents,^flex_bg,^uninit_bg,^64bit,^metadata_csum,^huge_file,^dir_nlink,^extra_isize,^orphan_file"
EXT3CONV="-O ^flex_bg"
MO="block_validity,nodelalloc"
iosize=$((16 * 1024 * 1024))
echo "+io" > $CG/cgroup.subtree_control

# one <name> <mkfs opts> <loop size in MiB, 0 = whole device> <iosize>
one() {
	local name=$1 mk=$2 mb=$3 iosize=$4 lim=""
	echo
	echo "===== $name: mkfs [$mk] loopsize ${mb}M iosize $iosize"
	[ "$mb" != 0 ] && lim="--sizelimit=$((mb * 1024 * 1024))"
	LOOP=$(losetup --direct-io=on --sector-size=$(blockdev --getss /dev/vdc) $lim -f --show /dev/vdc)
	mke2fs -q -F -t ext4 $mk $LOOP
	mount -t ext4 -o $MO $LOOP $M || return
	dumpe2fs -h $LOOP 2>/dev/null | grep -E "^Block size|^Block count|^Filesystem features"
	blksize=$(stat -f -c %S $M)
	devno=$(lsblk -dno MAJ:MIN $LOOP | tr -d ' ' | tr : ,)
	xfs_io -fc "pwrite 0 $iosize" $M/file > /dev/null
	umount $M; mount -t ext4 -o $MO $LOOP $M || return
	stat $M/file > /dev/null
	mkdir -p $CG/t563-a
	echo 'rwbs ~ "R*"' > $T/events/block/block_bio_queue/filter
	echo 'stacktrace:3 if rwbs ~ "R*"' > $T/events/block/block_bio_queue/trigger
	echo > $T/trace
	echo 1 > $T/events/block/block_bio_queue/enable
	( echo $BASHPID > $CG/t563-a/cgroup.procs
	  exec xfs_io -c "pwrite -b $blksize 0 $iosize" $M/file ) > /dev/null
	echo 0 > $T/events/block/block_bio_queue/enable
	echo '!stacktrace:3 if rwbs ~ "R*"' > $T/events/block/block_bio_queue/trigger
	echo "blksize=$blksize loop=$LOOP devno=$devno"
	echo "cgroup A io.stat: $(grep "^${devno/,/:} " $CG/t563-a/io.stat)"
	grep -v '^#' $T/trace > /vtmp/t563.trace.$name
	# read bios queued to the loop device: "... block_bio_queue: 7,0 R <sector> + <nsect> [comm]"
	grep "block_bio_queue: $devno R" $T/trace |
		sed -e 's/.*block_bio_queue: [0-9,]* \(R[A-Z]*\) \([0-9]*\) + \([0-9]*\) \[\(.*\)\]/\1 \2 \3 \4/' > /tmp/reads
	echo "read bios on $devno: $(wc -l < /tmp/reads), sectors: $(awk '{s+=$3} END {print s+0}' /tmp/reads), bytes: $(awk '{s+=$3} END {print s*512}' /tmp/reads)"
	echo "by comm/rwbs/size(sectors):"; awk '{print $4, $1, $3}' /tmp/reads | sort | uniq -c
	# fs block numbers that were read (every block of every bio)
	awk -v spb=$((blksize / 512)) '{for (s = $2; s < $2 + $3; s += spb) print s / spb}' /tmp/reads | sort -n > /tmp/readblks
	sync
	debugfs -R "stat /file" $LOOP 2>/dev/null | tr ',' '\n' |
		grep -oE '\((IND|DIND|TIND)\):[0-9]+' | cut -d: -f2 | sort -n > /tmp/indblks
	echo "indirect blocks of /file per debugfs: $(wc -l < /tmp/indblks) (= $(( $(wc -l < /tmp/indblks) * blksize )) bytes)"
	echo "blocks read that are indirect blocks of /file: $(comm -12 <(sort /tmp/readblks) <(sort /tmp/indblks) | wc -l)"
	echo "blocks read that are NOT indirect blocks of /file: $(comm -23 <(sort /tmp/readblks) <(sort /tmp/indblks) | tr '\n' ' ')"
	echo "indirect blocks of /file NOT read: $(comm -13 <(sort /tmp/readblks) <(sort /tmp/indblks) | tr '\n' ' ')"
	echo "first read events + stack traces:"
	grep -v '^#' $T/trace | grep -A14 "block_bio_queue: $devno R" | head -48 | cut -c1-200
	rmdir $CG/t563-a
	umount $M
	losetup -d $LOOP
}

one ext3-64M "$EXT3" 64 $iosize
one ext3-64M-8Mio "$EXT3" 64 $((8 * 1024 * 1024))
one ext3-whole "$EXT3" 0 $iosize
one ext3-64M-4k "-b 4096 $EXT3" 64 $iosize
one ext3conv-64M "$EXT3CONV" 64 $iosize
echo DONE
