# 버스 정보 서버

앱과 공공데이터(TAGO) 사이에서 답을 저장해 두고 나눠 주는 Cloudflare Workers 서버.

- `GET /v1/arrivals?city=34040&node=...`, `/v1/stop-routes` (`node=...`), `/v1/buses`, `/v1/route`, `/v1/route-stops` (`route=...`), `/v1/stops`, `/v1/routes`, `/v1/timetables`
- 답: `{"age": 받은 지 몇 초, "stale": 오래된 정보인지, "items": [...]}`. `stale`이면 `&wait=1`로 다시 물어 새 정보를 받는다.
- 모든 요청이 `BusHub`(Durable Object) 하나로 모여서, 같은 정류장을 여러 명이 봐도 TAGO에는 한 번만 묻고 하루 사용량을 센다.
- TAGO 도착 정보는 한동안(재어 보니 1~4분) 같은 답을 되풀이한다. 그래서 되풀이된 동안 지난 시간을 빼고, 7분 안에 온다는 버스는 버스 위치와 견줘서 이미 지나간 것을 뺀다(`src/passed.ts`, 재는 스크립트는 `check-passed.mjs`, `check-mismatch.mjs`).
- 7분보다 먼 버스의 노선도 90초마다 위치를 물어 정류장 수를 맞춘다. 재는 스크립트는 `check-shared-stops.mjs`(아산·천안 겹치는 정류장).
- 도착 정보에 아예 없는 노선도 시간표로 보아 다닐 시간이면 위치를 물어, 오고 있는 버스를 `notime: 1`로 넣는다. 앱은 몇 분 대신 정류장 수만 보여준다.
- 빨리 열리게: 최근 20분 안에 열린 정류장과 일주일 사이 비슷한 시각에 이틀 넘게 열린 정류장은 `alarm`이 30초마다 살펴 미리 받는다(`src/warm.ts`). 하루 사용량이 4,500번을 넘으면 멈춘다. 재는 스크립트는 `quiet=1`로 물어서 이 기록에 남지 않게 한다.
- 갖고 있던 도착 정보로 답할 때는 7분 안에 온다는 버스의 위치를 2초까지 기다려, 지나간 버스를 뺀 뒤 답한다.
- 노선마다 서는 정류장을 일주일에 한 번 모아서(`src/route-index.ts`), 처음 여는 정류장의 노선 목록도 바로 답한다. 재는 스크립트는 `check-speed.mjs`.
- 두 도시를 다니는 노선(900·910번)은 아산 데이터에 아산 회사 버스만, 천안 데이터에 천안 회사 버스만 나온다. 앱이 양쪽을 합친다.

## 시간표 바꾸기

TAGO에는 기점 출발 시각이 없어서 `src/timetables.ts`에 적는다. 아산 출처는 [아산시 버스정보시스템](https://bus.asan.go.kr/web/bus_timetable)과 [대중교통과 카카오톡 채널](https://pf.kakao.com/_iVxjSG/posts), 천안 출처는 [천안교통정보센터](https://its.cheonan.go.kr/bis/timeTable.do)와 [천안시청 카카오톡 채널](https://pf.kakao.com/_QBxaUxl/posts)이다. 한 노선만 고칠 때는 그 줄의 시각을 고치고 맨 뒤에 확인한 날을 붙인다(`t('288000025', '220', '...', '0640 1005', { checked: '2027-01-04' })`, 천안 노선은 `{ ...CHEONAN_SITE, checked: '...' }`). 푸시하면 앱이 하루 안에 새로 받는다. 추측한 시각은 넣지 않는다. 공휴일(`HOLIDAYS`)은 해마다 더한다. 천안 학생 노선이 방학에 쉬는 기간(`BREAKS`)은 방학마다 천안시 공지를 보고 바꾼다.

## 올리기

`server/`를 푸시하면 GitHub Actions가 시험하고 올린 뒤 속도를 잰다(`diag.sh`). 저장소 Settings → Secrets and variables → Actions 에 필요한 값:

- `CLOUDFLARE_API_TOKEN`: Cloudflare 토큰 ("Edit Cloudflare Workers" 템플릿)
- `TAGO_API_KEY`: 공공데이터포털 인증키

키는 코드에 쓰지 않는다.
