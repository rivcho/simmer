#!/bin/zsh
# Hardware test for SMC charge-control keys. Run with sudo while plugged in.
# Always restores CHIE and CHLT to their original values on exit.
set -u
CTL="${0:A:h}/../dist/chargectl"
LOG="${1:-/dev/stdout}"
[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

ORIG_CHIE=$($CTL smc CHIE | awk '{print $3}')
ORIG_CHLT=$($CTL smc CHLT | awk '{print $3}')
restore() {
  $CTL smc-write CHIE "$ORIG_CHIE" >/dev/null
  $CTL smc-write CHLT "$ORIG_CHLT" >/dev/null
  echo "restored: $($CTL smc CHIE CHLT | tr '\n' ' ')"
}
trap restore EXIT INT TERM

snap() {  # label
  local reason=$(ioreg -rn AppleSmartBattery -d1 | grep -o -E '"NotChargingReason"=[0-9]+' | head -1)
  echo "[$1] $($CTL status | head -2 | tr -s ' ' | tr '\n' ' ') $reason | $($CTL smc CHIE CHLT CHBI CHNC | awk '{printf "%s=%s ", $1, $3}')"
}

{
  echo "original CHIE=$ORIG_CHIE CHLT=$ORIG_CHLT"
  snap baseline
  echo "== Test 1: CHIE=08 (disable adapter)"
  $CTL smc-write CHIE 08
  sleep 10; snap "CHIE=08 +10s"
  $CTL smc-write CHIE "$ORIG_CHIE"
  sleep 10; snap "CHIE restored +10s"

  echo "== Test 2: CHLT=3c0500 (limit 60%)"
  $CTL smc-write CHLT 3c0500
  sleep 10; snap "CHLT=60 +10s"
  sleep 10; snap "CHLT=60 +20s"
  $CTL smc-write CHLT "$ORIG_CHLT"
  sleep 10; snap "CHLT restored +10s"
} 2>&1 | tee "$LOG"
