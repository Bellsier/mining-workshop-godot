#!/usr/bin/env bash
# Abnormal exit check (docs/qa/full-game-5-9.md). From the project root, with GODOT set to the Godot 4.4.1 binary:
#   GODOT=/path/to/godot tools/abnormal_exit_check.sh
# Kills the saving game at six moments (taskkill /F on Windows) and starts it again in the same isolated folder:
# the save must load as a normal save with nothing written before the kill lost.
G="${GODOT:-godot}"
pass=0; fail=0
for delay in 2.5 3.1 3.7 4.3 5.2 6.1; do
  tmp=$(mktemp -d)
  export APPDATA="$(cygpath -w "$tmp")" XDG_DATA_HOME="$(cygpath -m "$tmp")" MINING_QA_ISOLATED=1
  "$G" --headless --path . --script res://tools/abnormal_exit_check.gd -- --phase=write > "$tmp/write.log" 2>&1 &
  pid=$!
  sleep "$delay"
  wpid=$(cat /proc/$pid/winpid 2>/dev/null)
  if [[ -n "$wpid" ]]; then taskkill //F //T //PID "$wpid" >/dev/null 2>&1; else kill -9 "$pid" 2>/dev/null; fi
  wait $pid 2>/dev/null
  last=$(grep -o "WROTE [0-9]*" "$tmp/write.log" | tail -1)
  read=$("$G" --headless --path . --script res://tools/abnormal_exit_check.gd -- --phase=read 2>&1 | grep "ABNORMAL EXIT READ")
  echo "delay=$delay last=[$last] -> $read"
  got=$(echo "$read" | awk '{print $5}'); want=${last#WROTE }
  if [[ "$read" == *"READ OK"* && "$got" -ge "$want" ]]; then pass=$((pass+1)); else fail=$((fail+1)); fi
done
echo "ABNORMAL EXIT pass=$pass fail=$fail"
