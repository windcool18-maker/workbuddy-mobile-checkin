#!/usr/bin/env bash
# WorkBuddy 每日签到 v1.3.0 —— 技能目录内副本（防沙箱重置，随技能一起保留）
# 幂等；退出码 0=OK/SKIP、1=FAIL、2=AUTH_ERROR
# v1.3.0: 失败时先跑 doctor.py 做根因分类，汇报直接带病因，不用每次人工排查。
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY=python3
command -v "$PY" >/dev/null 2>&1 || PY=python

OUT="$("$PY" "$HERE/checkin.py" --no-notify 2>&1)"
RC=$?
echo "$OUT"

attempt=1
while [ "$RC" -eq 1 ] && [ "$attempt" -lt 3 ]; do
  sleep 5
  echo "RETRY attempt=$((attempt + 1))"
  OUT="$("$PY" "$HERE/checkin.py" --no-notify 2>&1)"
  RC=$?
  echo "$OUT"
  attempt=$((attempt + 1))
done

# 失败后置诊断：输出根因分类（只读，不影响退出码）
if [ "$RC" -ne 0 ]; then
  echo "---- doctor 根因诊断 ----"
  "$PY" "$HERE/doctor.py" 2>&1 | tail -n 8
fi
exit "$RC"
