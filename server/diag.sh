#!/usr/bin/env bash
# 올린 서버에서 TAGO까지 얼마나 걸리는지 잰다. 결과에는 시간만 나오고 키는 나오지 않는다.
# 사용: SERVER=https://... DIAG_TOKEN=... ./diag.sh
set -euo pipefail
api() { curl -sS --max-time 60 -H "Authorization: Bearer $DIAG_TOKEN" "$SERVER$1"; }

echo "== 정류장 목록 (처음 / 두 번째)"
for _ in 1 2; do curl -sS --max-time 60 -o stops.json -w '%{http_code} %{time_total}초\n' "$SERVER/v1/stops?city=34040"; done
if ! jq -e '.items' stops.json >/dev/null; then cat stops.json; exit 1; fi
mapfile -t nodes < <(jq -r '[.items[] | select(.nodenm | test("온양온천역|아산시청|천안아산역|터미널"))][0:6][].nodeid' stops.json)
echo "시험 정류장: ${nodes[*]}"

for from in worker hub; do
  echo "== $from 에서 TAGO로 한 번씩 15번"
  for i in $(seq 15); do api "/diag/$from?city=34040&node=${nodes[$((i % ${#nodes[@]}))]}"; echo; done | tee "$from.txt"
  jq -s 'def med: sort | .[length/2|floor]; {성공: (map(select(.ok))|length), 전체: length, 중간값ms: (map(select(.ok).ms)|med), 최대ms: (map(.ms)|max)}' "$from.txt"
done

echo "== 앱이 쓰는 주소: 처음 여는 정류장 / 바로 다시"
for node in "${nodes[@]}"; do
  for _ in 1 2; do curl -sS --max-time 60 -o /dev/null -w "$node %{http_code} %{time_total}초\n" "$SERVER/v1/arrivals?city=34040&node=$node"; done
done
echo "== 오늘 쓴 횟수"; api /diag/usage; echo
