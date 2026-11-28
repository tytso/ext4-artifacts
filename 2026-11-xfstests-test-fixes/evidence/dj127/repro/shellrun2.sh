#!/bin/bash
# usage: shellrun.sh <vm-name> <kernel> <guest-command> [timeout]
S=/tmp/ext4-triage; W=$S/dj127
vm=$1; kernel=$2; cmd=$3; to=${4:-300}
export VMROOT=$W
expect -c "
  set timeout $to
  spawn $S/runvm.sh $vm $kernel $EXTRA -o \"oops=panic panic=-1\" shell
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
