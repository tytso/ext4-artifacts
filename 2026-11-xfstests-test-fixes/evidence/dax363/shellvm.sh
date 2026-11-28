#!/bin/bash
# usage: shellvm.sh <vm-name> <bzImage> <guest-script> [timeout]
# boots a "-c ext4/dax shell" VM (so the pmem devices exist), copies the
# reproducers into the VM's /vtmp and runs /vtmp/<guest-script> there.
W=/tmp/ext4-triage/dax363
S=/tmp/ext4-triage
name=$1; kernel=$2; script=$3; tmo=${4:-300}
V=$W/vm-$name
mkdir -p $V/vtmp
cp $W/repro/eofz $W/repro/*.sh $V/vtmp/ 2>/dev/null
chmod +x $V/vtmp/*
export VMROOT=$W
exec expect -c "
  set timeout $tmo
  spawn $S/runvm.sh $name $kernel -c ext4/dax -o \"oops=panic panic=-1\" shell
  expect {
    \"\\x1b\\[6n\"          { send \"\\x1b\\[24;80R\"; exp_continue }
    \"root@kvm-xfstests\" { send \"/vtmp/$script; poweroff -f\\r\" }
    \"Kernel panic\"      { send \"\\x01x\"; exit 2 }
    timeout             { send \"\\x01x\"; exit 3 }
  }
  expect {
    eof                 { exit 0 }
    \"Kernel panic\"      { send \"\\x01x\"; exit 2 }
    timeout             { send \"\\x01x\"; exit 3 }
  }
"
