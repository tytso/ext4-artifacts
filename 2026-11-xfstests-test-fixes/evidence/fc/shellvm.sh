#!/bin/bash
# usage: shellvm.sh <vm-name> <kernel> <timeout-secs> <guest command line>
W=/tmp/ext4-triage/fc
mkdir -p $W/vm-$1/vtmp
cp -f $W/scripts/* $W/vm-$1/vtmp/ 2>/dev/null
exec expect -f $W/shellvm.exp "$1" "$2" "$3" "$4"
