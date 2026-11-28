#!/bin/bash
# Run the real generic/757 (and optionally others) with a replacement e2fsck.
# usage: t757.sh <tag> <count> <cfgs> <tests> [e2fsck-binary-in-/vtmp]
TAG=$1; CNT=$2; CFG=$3; TESTS=$4; BIN=$5
exec > /vtmp/t757-$TAG.out 2>&1
if [ -n "$BIN" ]; then
	for f in e2fsck fsck.ext2 fsck.ext3 fsck.ext4; do cp -f /vtmp/$BIN /usr/sbin/$f; done
fi
e2fsck -V 2>&1 | head -1; md5sum /usr/sbin/e2fsck /usr/sbin/fsck.ext4
uname -r
FSTESTCFG="$CFG" FSTESTSET="$TESTS" FSTESTOPT="count $CNT aex" /root/runtests.sh 2>&1 | grep -a -E '^(BEGIN|Ran|Failures|Passed|Failed|generic/|ext4/)' | cut -c1-200
mkdir -p /vtmp/res-$TAG
for d in /results/ext4/results-*; do for f in $d/generic/*.out.bad*; do [ -f $f ] && { echo "== $f"; head -5 $f | cut -c1-200; cp $f /vtmp/res-$TAG/$(basename $d)-$(basename $f); }; done; done
