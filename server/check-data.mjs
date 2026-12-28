// 앱이 받는 정류장·노선 정보가 공공데이터 원본과 같은지, 서로 앞뒤가 맞는지 모두 견준다. 버스 위치는 ROUTES개 노선만 묻는다.
// 사용: SERVER=https://... TAGO_API_KEY=... node check-data.mjs
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const pace = (gap) => { let next = 0; return async () => { const at = Math.max(Date.now(), next); next = at + gap; await sleep(at - Date.now()); }; };
const serverTurn = pace(280), tagoTurn = pace(150); // 서버는 한 곳에서 1분에 240번까지만 받는다
const each = async (list, n, f) => { const left = [...list]; await Promise.all(Array.from({ length: n }, async () => { while (left.length) await f(left.shift()); })); };
const clock = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(11, 19);
const retry = async (what, f) => {
  for (let i = 1; ; i++) {
    try { return await f(); } catch (e) { if (i === 5) throw new Error(`${what}: ${e.message}`); await sleep(1500 * i); }
  }
};
const get = (path) => retry(path, async () => {
  await serverTurn();
  const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) });
  const j = await r.json();
  if (!r.ok) throw new Error(`${r.status} ${j.error}`);
  return j.items;
});
const key = process.env.TAGO_API_KEY.trim(), encoded = key.includes('%') ? key : encodeURIComponent(key);
const tago = (path, params) => retry(path, async () => {
  await tagoTurn();
  let body;
  // 주소에 키가 있으므로 원래 오류는 내보내지 않는다
  try { body = await (await fetch(`https://apis.data.go.kr/1613000/${path}?serviceKey=${encoded}&${new URLSearchParams({ ...params, pageNo: '1', _type: 'json' })}`, { signal: AbortSignal.timeout(40000) })).json(); } catch { throw new Error('답을 못 받음'); }
  if (String(body?.response?.header?.resultCode) !== '00') throw new Error(`오류 ${body?.response?.header?.resultCode}`);
  const item = body.response.body?.items?.item;
  return { total: Number(body.response.body?.totalCount), items: Array.isArray(item) ? item : item ? [item] : [] };
});
const text = (v) => String(v ?? '').trim();
const digits = (id) => String(id).replace(/^[A-Z]+/, '');
const show = (title, list, max = 25) => { console.log(`${list.length === 0 ? 'o' : 'X'} ${title}: ${list.length}곳`); for (const x of list.slice(0, max)) console.log(`    ${x}`); };
const diff = (a, b, fields) => fields.filter((f) => text(a[f]) !== text(b[f])).map((f) => `${f} 앱 "${text(a[f])}" 원본 "${text(b[f])}"`);

const world = {};
for (const [city, name] of [['34040', '아산'], ['34010', '천안']]) {
  console.log(`\n== ${name} ${clock()}`);
  const [stops, routes, oStops, oRoutes, tables] = await Promise.all([get(`stops?city=${city}`), get(`routes?city=${city}`),
    tago('BusSttnInfoInqireService/getSttnNoList', { cityCode: city, numOfRows: '10000' }), tago('BusRouteInfoInqireService/getRouteNoList', { cityCode: city, numOfRows: '2000' }), get(`timetables?city=${city}`)]);
  console.log(`정류장 앱 ${stops.length} 원본 ${oStops.items.length} (전체 ${oStops.total}), 노선 앱 ${routes.length} 원본 ${oRoutes.items.length} (전체 ${oRoutes.total})`);
  const compare = (mine, theirs, id, fields) => {
    const o = new Map(theirs.map((x) => [x[id], x])), m = new Set(mine.map((x) => x[id]));
    return [...mine.flatMap((x) => (o.has(x[id]) ? diff(x, o.get(x[id]), fields).map((d) => `${x[id]} ${d}`) : [`${x[id]} 원본에 없음`])), ...theirs.filter((x) => !m.has(x[id])).map((x) => `${x[id]} ${x.nodenm ?? x.routeno} 앱에 없음`)];
  };
  show('정류장 목록이 원본과 다름', compare(stops, oStops.items, 'nodeid', ['nodenm', 'nodeno', 'gpslati', 'gpslong']));
  show('노선 목록이 원본과 다름', compare(routes, oRoutes.items, 'routeid', ['routeno', 'routetp', 'startnodenm', 'endnodenm', 'startvehicletime', 'endvehicletime']));
  show('같은 id가 두 번', [stops.map((s) => s.nodeid), routes.map((r) => r.routeid)].flatMap((l) => l.filter((x, i) => l.indexOf(x) !== i)));
  show('좌표가 이상한 정류장', stops.filter((s) => !(s.gpslati > 36.5 && s.gpslati < 37.1 && s.gpslong > 126.7 && s.gpslong < 127.5)).map((s) => `${s.nodeid} ${s.nodenm} ${s.gpslati},${s.gpslong}`));

  const byId = new Map(stops.map((s) => [s.nodeid, s]));
  const paths = new Map(), wrong = [], strange = [], ends = [], failed = [];
  await each(routes, 6, async (r) => {
    try {
      const [mine, o] = await Promise.all([get(`route-stops?city=${city}&route=${r.routeid}`), tago('BusRouteInfoInqireService/getRouteAcctoThrghSttnList', { cityCode: city, routeId: r.routeid, numOfRows: '500' })]);
      const sort = (l) => [...l].sort((a, b) => a.nodeord - b.nodeord);
      const a = sort(mine), b = sort(o.items), label = `${r.routeno} ${r.routeid}`;
      paths.set(r.routeid, a);
      const line = (l) => l.map((s) => `${s.nodeord}:${s.nodeid}`).join(' ');
      if (line(a) !== line(b)) wrong.push(`${label} 앱 ${a.length}곳 원본 ${b.length}곳`);
      if (a.length === 0) { strange.push(`${label} 정류장이 없음`); return; }
      const lost = a.filter((s) => !byId.has(s.nodeid));
      if (lost.length) strange.push(`${label} 정류장 목록에 없는 곳 ${lost.length}: ${lost.slice(0, 3).map((s) => `${s.nodeid} ${s.nodenm}`)}`);
      const moved = a.filter((s) => byId.has(s.nodeid) && (text(byId.get(s.nodeid).nodenm) !== text(s.nodenm) || Math.abs(byId.get(s.nodeid).gpslati - s.gpslati) > 0.0005 || Math.abs(byId.get(s.nodeid).gpslong - s.gpslong) > 0.0005));
      if (moved.length) strange.push(`${label} 정류장 목록과 이름·자리가 다른 곳 ${moved.length}: ${moved.slice(0, 2).map((s) => `${s.nodeid} ${s.nodenm}/${byId.get(s.nodeid).nodenm}`)}`);
      if (new Set(a.map((s) => s.nodeord)).size < a.length) strange.push(`${label} 같은 순번이 두 번`);
      if (text(a[0].nodenm) !== text(r.startnodenm) || text(a.at(-1).nodenm) !== text(r.endnodenm)) ends.push(`${label} 목록 "${r.startnodenm} → ${r.endnodenm}" 실제 "${a[0].nodenm} → ${a.at(-1).nodenm}"`);
    } catch (e) { failed.push(e.message); }
  });
  console.log(`${clock()} 노선마다 정류장 순서 ${paths.size}/${routes.length}개 견줌`);
  show('노선의 정류장 순서가 원본과 다름', wrong);
  show('노선의 정류장이 정류장 목록과 안 맞음', strange);
  show('노선 이름의 기점·종점이 실제 첫·마지막 정류장과 다름 (원본이 그런 것)', ends, 12);
  show('못 받음', failed);
  show('시간표에 있는데 노선 목록에 없음', tables.filter((t) => !routes.some((r) => r.routeid === t.routeid)).map((t) => `${t.routeid} ${t.start}`));
  show('시간표가 없는 노선', routes.filter((r) => !tables.some((t) => digits(t.routeid) === digits(r.routeid))).map((r) => `${r.routeno} ${r.routeid}`));
  world[city] = { stops, routes, paths };
}

// 정류장 화면의 노선 목록과 노선 화면의 정류장 목록이 서로 맞는지: 두 도시에 같이 있는 정류장 전부와, 노선이 많은 정류장
console.log(`\n== 정류장 화면의 노선 목록 ↔ 노선 화면의 정류장 목록 ${clock()}`);
const both = new Set(world['34040'].stops.map((s) => digits(s.nodeid)).filter((d) => world['34010'].stops.some((s) => digits(s.nodeid) === d)));
const off = [], lost = [];
let looked = 0;
for (const city of ['34040', '34010']) {
  const { stops, routes, paths } = world[city];
  const at = new Map();
  for (const [route, l] of paths) for (const s of l) (at.get(s.nodeid) ?? at.set(s.nodeid, new Set()).get(s.nodeid)).add(route);
  const no = new Map(routes.map((r) => [r.routeid, r.routeno]));
  const busy = [...stops].sort((a, b) => (at.get(b.nodeid)?.size ?? 0) - (at.get(a.nodeid)?.size ?? 0)).slice(0, 80);
  await each(new Set([...busy, ...stops.filter((s) => both.has(digits(s.nodeid)))]), 6, async (s) => {
    try {
      const mine = new Set((await get(`stop-routes?city=${city}&node=${s.nodeid}`)).map((r) => r.routeid)), want = at.get(s.nodeid) ?? new Set();
      looked++;
      const miss = [...want].filter((r) => !mine.has(r)), extra = [...mine].filter((r) => !want.has(r));
      if (miss.length || extra.length) off.push(`${s.nodenm} ${s.nodeid}: 정류장 화면에 빠짐 [${miss.map((r) => `${no.get(r)} ${r}`)}] 노선 화면에 없음 [${extra.map((r) => `${no.get(r) ?? '?'} ${r}`)}]`);
    } catch (e) { lost.push(e.message); }
  });
}
console.log(`정류장 ${looked}곳 견줌`);
show('두 화면의 노선이 다른 정류장', off, 40);
show('못 받음', lost);

// 달리는 버스가 앞으로 설 정류장의 도착 정보에 맞게 나오는지
console.log(`\n== 정류장 화면 ↔ 버스 화면, 지금 다니는 버스 ${clock()}`);
const sum = { 맞음: 0, '시간 확인 중': 0, 빠짐: 0, 어긋남: 0 };
let calls = 0;
for (const [city, name] of [['34040', '아산'], ['34010', '천안']]) {
  const { routes, paths } = world[city];
  const max = Number(process.env.ROUTES ?? 20);
  let seen = 0;
  for (const r of [...routes].sort(() => Math.random() - 0.5)) {
    if (seen >= max || calls > 150) break;
    try {
      const stops = paths.get(r.routeid) ?? [];
      const locate = async () => { calls++; return (await get(`buses?city=${city}&route=${r.routeid}&wait=1`)).filter((b) => b.nodeord > (stops[0]?.nodeord ?? 1)); };
      let buses = await locate();
      const bus = buses[Math.floor(Math.random() * buses.length)];
      const gap = [3, 6, 12][seen % 3];
      const s = bus && stops.find((x) => x.nodeord >= bus.nodeord + gap);
      if (!s) continue;
      seen++;
      for (let round = 1; ; round++) {
        const mine = (await get(`arrivals?city=${city}&node=${s.nodeid}&quiet=1&wait=1`)).filter((a) => a.routeid === r.routeid).sort((a, b) => a.arrprevstationcnt - b.arrprevstationcnt);
        buses = await locate();
        const here = stops.filter((x) => x.nodeid === s.nodeid).map((x) => x.nodeord);
        const real = buses.map((b) => Math.min(...here.map((o) => o - b.nodeord).filter((n) => n > 0))).filter(Number.isFinite).sort((a, b) => a - b);
        const ok = mine.length > 0 && real.some((n) => Math.abs(n - mine[0].arrprevstationcnt) <= 1);
        if (!ok && real.length === 0 && mine.length === 0) break; // 그사이 지나감
        // 받은 때가 달라서 어긋난 것인지 한 번 더 본다
        if (!ok && round === 1) { await sleep(20_000); continue; }
        const kind = ok ? (mine[0].notime ? '시간 확인 중' : '맞음') : mine.length ? '어긋남' : '빠짐';
        sum[kind]++;
        console.log(`  ${ok ? 'o' : 'X'} ${name} ${r.routeno} ${r.routeid} → ${s.nodenm} ${s.nodeid}: 정류장 화면 [${mine.map((a) => `${a.arrprevstationcnt}전${a.notime ? '?' : ` ${a.arrtime}초`}`).join(', ')}] 버스 화면 [${real.map((n) => `${n}전`).join(', ')}] ${kind}`);
        break;
      }
    } catch (e) { console.log(`  ? ${r.routeno} ${e.message}`); }
  }
}
console.log(`${clock()} ${JSON.stringify(sum)} 위치 ${calls}번 물음`);
