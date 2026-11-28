#!/bin/bash
# Usage: runvm.sh <name> <kernel-build-dir-or-bzImage> <kvm-xfstests args...>
# Creates (once) a private set of sparse scratch disks under
# $S/vm-<name> and runs kvm-xfstests against them, so that several VMs
# can run at the same time without sharing disks, ports or snapshots.
S=./scratch
name=$1; shift
kernel=$1; shift
V=$S/vm-$name
if [ ! -f $V/kvm.conf ]; then
	mkdir -p $V/tmp $V/vtmp $V/disks
	for d in vdb:5g vdc:5g vdd:5g vde:20g vdf:20g vdg:5g vdi:1g vdj:1g; do
		qemu-img create -q -f raw $V/disks/${d%:*} ${d#*:}
	done
	/sbin/mke2fs -q -t ext4 -F $V/disks/vdb
	/sbin/mke2fs -q -t ext4 -F $V/disks/vdg
	cat > $V/kvm.conf <<EOF
VDB=$V/disks/vdb
VDC=$V/disks/vdc
VDD=$V/disks/vdd
VDE=$V/disks/vde
VDF=$V/disks/vdf
VDG=$V/disks/vdg
VDI=$V/disks/vdi
VDJ=$V/disks/vdj
SERIAL=""
GDB=""
MONITOR=""
EOF
fi
export TMPDIR=$V/tmp XFSTESTS_CONFIG=$V/kvm.conf
exec kvm-xfstests --no-log --virtfs $V/vtmp --kernel $kernel "$@"
