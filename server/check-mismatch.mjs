// 도착 정보와 버스 위치가 서로 맞는지 여러 노선·정류장에서 한꺼번에 견준다.
// 1) 버스가 오고 있는데 도착 정보에 없는지 2) 붐비는 정류장에 지나간 버스가 남는지 3) 도착 정보가 멈춘 동안 남은 시간이 얼마나 틀리는지
// 사용: SERVER=https://... node check-mismatch.mjs
const get = async (path) => {
  const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) });
  const j = await r.json();
  if (!r.ok) throw new Error(`${r.status} ${j.error}`);
  return j;
};
const tryGet = (path) => get(path).catch((e) => (console.log(`실패 ${path}: ${e.message}`), null));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const clock = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(11, 19);
/** 한꺼번에 4개씩 */
const each = async (list, f) => {
  const left = [...list];
  await Promise.all(Array.from({ length: 4 }, async () => { while (left.length) await f(left.shift()); }));
};
const short = (a) => `${a.arrtime}초/${a.arrprevstationcnt}전`;
const watch = [];

for (const [city, prefix] of [['34040', '아산'], ['34010', '천안']]) {
  const routes = (await get(`routes?city=${city}`)).items;
  const step = Math.max(1, Math.floor(routes.length / 45));
  const offset = Math.floor(Math.random() * step);
  let seen = 0;
  await each(routes.filter((_, i) => i % step === offset), async (r) => {
    if (seen >= 14) return;
    const loc = await tryGet(`buses?city=${city}&route=${r.routeid}&wait=1`);
    if (!loc?.items.length || seen >= 14) return;
    seen++;
    const stops = (await tryGet(`route-stops?city=${city}&route=${r.routeid}`))?.items.sort((a, b) => a.nodeord - b.nodeord);
    if (!stops?.length) return;
    const last = stops.at(-1).nodeord;
    const byOrd = new Map(stops.map((s) => [s.nodeord, s]));
    const ids = loc.items.map((b) => b.vehicleno);
    const odd = [
      new Set(ids).size < ids.length && '같은 차 두 번',
      loc.items.some((b) => !byOrd.has(b.nodeord)) && '순번이 목록에 없음',
      loc.items.some((b) => byOrd.has(b.nodeord) && byOrd.get(b.nodeord).nodeid !== b.nodeid) && '순번과 정류장이 다름',
      loc.items.some((b) => b.nodeord >= last) && '종점에 있는 차',
      new Set(stops.map((s) => s.nodeid)).size < stops.length && '두 번 서는 정류장 있음',
    ].filter(Boolean);
    console.log(`\n[${prefix}] ${r.routeno} ${r.routeid} 정류장 ${stops.length} 버스 ${loc.items.map((b) => b.nodeord).join(',')} ${odd.join(' / ')}`);
    const bus = loc.items[Math.floor(loc.items.length / 2)];
    for (const gap of [2, 8, 25]) {
      const s = stops.find((x) => x.nodeord >= bus.nodeord + gap);
      if (!s) continue;
      const arr = await tryGet(`arrivals?city=${city}&node=${s.nodeid}&quiet=1&wait=1`);
      if (!arr) continue;
      const mine = arr.items.filter((a) => a.routeid === r.routeid).sort((a, b) => a.arrprevstationcnt - b.arrprevstationcnt);
      const real = loc.items.map((b) => s.nodeord - b.nodeord).filter((n) => n > 0).sort((a, b) => a - b);
      const note = real.length && !mine.length ? '★오는 버스가 도착 정보에 없음' : mine.length && !real.length ? '★도착 정보에만 있음'
        : mine.length && mine[0].arrprevstationcnt < real[0] - 1 ? '★더 가깝다고 함' : '';
      console.log(`  순번 ${s.nodeord} ${s.nodenm}: 도착 [${mine.map(short).join(', ')}] 위치로는 [${real.join(',')}]전 ${note}`);
      if (gap === 25 && mine.length && watch.length < 10) watch.push({ city, r, s });
    }
  });

  // 붐비는 정류장
  const all = (await get(`stops?city=${city}`)).items;
  const names = city === '34040' ? ['온양온천역', '아산시외버스터미널', '천안아산역'] : ['천안역', '종합터미널', '두정역', '천안아산역'];
  const hubs = names.flatMap((n) => all.filter((s) => String(s.nodenm).replace(/\s/g, '').includes(n)).slice(0, 3));
  await each(hubs, async (s) => {
    const arr = await tryGet(`arrivals?city=${city}&node=${s.nodeid}&quiet=1&wait=1`);
    if (!arr) return;
    const near = [...new Set(arr.items.filter((a) => a.arrtime <= 420).sort((a, b) => a.arrtime - b.arrtime).map((a) => a.routeid))];
    console.log(`\n[${prefix} 붐비는 곳] ${s.nodenm} ${s.nodeid}: ${arr.items.length}대, 7분 안 노선 ${near.length}개`);
    for (const id of near.slice(6)) {
      const loc = await tryGet(`buses?city=${city}&route=${id}&wait=1`);
      const st = (await tryGet(`route-stops?city=${city}&route=${id}`))?.items;
      const here = st?.filter((x) => x.nodeid === s.nodeid).map((x) => x.nodeord) ?? [];
      const mine = arr.items.filter((a) => a.routeid === id);
      console.log(`  ${mine[0].routeno} 견주지 않음 [${mine.map(short).join(', ')}] 순번 ${here} 버스 ${loc?.items.map((b) => b.nodeord)}`);
    }
  });
}

// 두 도시에 같이 있는 노선이 양쪽에서 같은 답인지
const [asan, cheonan] = await Promise.all(['34040', '34010'].map(async (c) => (await get(`routes?city=${c}`)).items));
const digits = (id) => String(id).replace(/^[A-Z]+/, '');
const shared = asan.filter((a) => cheonan.some((c) => digits(c.routeid) === digits(a.routeid)));
console.log(`\n두 도시에 같이 있는 노선 ${shared.length}개: ${shared.map((r) => r.routeno).join(',')}`);
await each(shared.slice(0, 12), async (a) => {
  const id = digits(a.routeid);
  const [x, y] = await Promise.all([tryGet(`buses?city=34040&route=ASB${id}&wait=1`), tryGet(`buses?city=34010&route=CAB${id}&wait=1`)]);
  console.log(`  ${a.routeno} 아산 [${x?.items.map((b) => `${b.vehicleno}@${b.nodeord}`)}] 천안 [${y?.items.map((b) => `${b.vehicleno}@${b.nodeord}`)}]`);
});

console.log(`\n${clock()} 지켜보기 ${watch.length}곳`);
await Promise.all(watch.map(async ({ city, r, s }) => {
  const lines = [`\n== ${r.routeno} ${r.routeid} → ${s.nodenm} ${s.nodeid} 순번 ${s.nodeord}`];
  for (let i = 0; i < 26; i++) {
    const [arr, loc] = await Promise.all([tryGet(`arrivals?city=${city}&node=${s.nodeid}&quiet=1&wait=1`), tryGet(`buses?city=${city}&route=${r.routeid}&wait=1`)]);
    lines.push(`${clock()} 나이 ${arr?.age} [${arr?.items.filter((a) => a.routeid === r.routeid).map(short).join(', ')}] 위치 ${loc?.items.map((b) => `${b.vehicleno}@${b.nodeord}`).join(' ')}`);
    await sleep(17_000);
  }
  console.log(lines.join('\n'));
}));
