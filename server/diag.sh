#!/usr/bin/env bash
# 올린 서버에서 TAGO까지 얼마나 걸리는지 잰다. 결과에는 시간만 나오고 키는 나오지 않는다.
# 사용: SERVER=https://... DIAG_TOKEN=... ./diag.sh
set -euo pipefail
api() { curl -sS --max-time 60 -H "Authorization: Bearer $DIAG_TOKEN" "$SERVER$1"; }

# 새 workers.dev 주소는 인증서가 나올 때까지 몇 분 걸릴 수 있다
for i in $(seq 40); do
  curl -sS --max-time 10 -o /dev/null "$SERVER/" 2>/dev/null && break
  [ "$i" -lt 40 ] || { echo "주소가 아직 열리지 않음"; exit 1; }
  sleep 10
done

echo "== 정류장 목록 (처음 / 두 번째)"
for _ in 1 2; do curl -sS --max-time 60 -o stops.json -w '%{http_code} %{time_total}초\n' "$SERVER/v1/stops?city=34040"; done
if ! jq -e '.items' stops.json >/dev/null; then cat stops.json; exit 1; fi
mapfile -t nodes < <(jq -r '[.items[] | select(.nodenm | test("온양온천역|아산시청|천안아산역|터미널"))][0:6][].nodeid' stops.json)
echo "시험 정류장: ${nodes[*]}"

probe() {
  for i in $(seq 6); do api "/diag/$1?city=34040&node=${nodes[$((i % ${#nodes[@]}))]}" || true; echo; done > "$1.txt"
}
probe worker & probe hub & wait
for from in worker hub; do
  echo "== $from 에서 TAGO로 한 번씩 6번"
  cat "$from.txt"
  jq -R 'fromjson? // empty' "$from.txt" | jq -s 'def med: sort | .[length/2|floor]; {"성공": (map(select(.ok))|length), "전체": length, "중간값ms": (map(select(.ok).ms)|med), "최대ms": (map(.ms)|max)}'
done

echo "== 앱이 쓰는 주소: 처음 여는 정류장 / 바로 다시"
for node in "${nodes[@]}"; do
  for _ in 1 2; do curl -sS --max-time 60 -o /dev/null -w "$node %{http_code} %{time_total}초\n" "$SERVER/v1/arrivals?city=34040&node=$node&quiet=1"; done
done
echo "== 쌍용초등학교 입구(1117)에 서는 노선"
one=$(jq -r '[.items[] | select((.nodeno|tostring) == "1117")][0].nodeid' stops.json)
curl -sS --max-time 60 "$SERVER/v1/stop-routes?city=34040&node=$one"; echo
curl -sS --max-time 60 "$SERVER/v1/routes?city=34040" | jq -c '.items[] | select((.routeno|tostring) == "220" or (.routeno|tostring) == "240")'
echo "== 오늘 쓴 횟수"; api /diag/usage; echo
