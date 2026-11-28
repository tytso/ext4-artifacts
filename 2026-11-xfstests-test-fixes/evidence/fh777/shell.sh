#!/bin/bash
# Usage: shell.sh <vm-name> <kernel> <guest command line>
# Boots a kvm-xfstests shell VM, runs the guest command, powers off.
W=/tmp/ext4-triage/fh777
name=$1; kernel=$2; cmd=$3
mkdir -p $W/vm-$name/vtmp
cp $W/guest/* $W/vm-$name/vtmp/
export VMROOT=$W
expect -c "
  set timeout ${TMO:-600}
  spawn /tmp/ext4-triage/runvm.sh $name $kernel -o \"oops=panic panic=-1\" shell
  expect {
    \"\\x1b\\[6n\"          { send \"\\x1b\\[24;80R\"; exp_continue }
    \"root@kvm-xfstests\" { send \"$cmd; poweroff -f\\r\" }
    \"Kernel panic\"      { send \"\\x01x\"; exit 2 }
    timeout             { send \"\\x01x\"; exit 3 }
  }
  expect {
    eof                 { exit 0 }
    \"Kernel panic\"      { send \"\\x01x\"; exit 2 }
    timeout             { send \"\\x01x\"; exit 3 }
  }
"
