// 아산·천안 데이터에 둘 다 있는 노선(900·910번 등)과 정류장이 앱에서 하나로 잘 합쳐지는지 본다.
// 1) 두 도시의 정류장 순서가 같은지, 앱이 같은 정류장으로 묶는지 (위치 호출 없음)
// 2) 같은 차가 양쪽에 두 번 나오는지, 오는 버스가 정류장 화면에서 빠지는지 (위치 호출은 노선과 정류장 수만큼만)
// 사용: SERVER=https://... ROUTES=20 PLACES=5 node check-shared-routes.mjs
const get = async (path, tries = 3) => {
  const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) });
  const j = await r.json();
  if (r.ok) return j;
  if (tries > 1) return get(path, tries - 1);
  throw new Error(`${r.status} ${j.error}`);
};
const each = async (list, n, f) => {
  const left = [...list];
  await Promise.all(Array.from({ length: n }, async () => { while (left.length) await f(left.shift()).catch((e) => console.log(`실패 ${e.message}`)); }));
};
const clock = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(11, 19);
const digits = (id) => String(id).replace(/^[A-Z]+/, '');
const norm = (s) => String(s).replace(/\s/g, '');
const MAX_ROUTES = Number(process.env.ROUTES ?? 20), MAX_PLACES = Number(process.env.PLACES ?? 5);

const [asan, cheonan, ra, rc] = (await Promise.all([get('stops?city=34040'), get('stops?city=34010'), get('routes?city=34040'), get('routes?city=34010')])).map((x) => x.items);
// 앱(StopMerger)과 같은 규칙: 15m 안이거나, 30m 안이고 이름이 같으면 가까운 쌍부터 묶는다
const near = [];
for (const a of asan) for (const c of cheonan) {
  if (Math.abs(a.gpslati - c.gpslati) > 0.0005) continue;
  const d = Math.hypot((a.gpslati - c.gpslati) * 111195, (a.gpslong - c.gpslong) * 111195 * Math.cos(a.gpslati * Math.PI / 180));
  if (d <= 15 || (d <= 30 && norm(a.nodenm) === norm(c.nodenm))) near.push({ a, c, d });
}
const mate = new Map();
for (const p of near.sort((x, y) => x.d - y.d)) if (!mate.has(p.a.nodeid) && !mate.has(p.c.nodeid)) { mate.set(p.a.nodeid, p.c.nodeid); mate.set(p.c.nodeid, p.a.nodeid); }
const cById = new Map(rc.map((r) => [digits(r.routeid), r]));
const shared = ra.filter((r) => cById.has(digits(r.routeid))).map((r) => ({ a: r, c: cById.get(digits(r.routeid)), k: digits(r.routeid) }));
console.log(`${clock()} 묶이는 정류장 ${mate.size / 2}쌍, 양쪽에 있는 노선 ${shared.length}개: ${shared.map((s) => s.a.routeno + (String(s.a.routeno) === String(s.c.routeno) ? '' : `/${s.c.routeno}`)).join(' ')}`);
// 번호가 같은데 id가 달라서 앱이 따로 보여주는 노선
const nos = new Map();
for (const r of [...ra, ...rc]) { const l = nos.get(String(r.routeno)) ?? []; l.push(r); nos.set(String(r.routeno), l); }
const apart = [...nos].filter(([, l]) => l.some((r) => r.routeid.startsWith('ASB')) && l.some((r) => r.routeid.startsWith('CAB')) && !l.some((r) => shared.some((s) => s.k === digits(r.routeid))));
console.log(`번호는 같은데 id가 다른 노선 ${apart.length}개: ${apart.map(([n, l]) => `${n}(${l.map((r) => `${r.routeid.slice(0, 1)}:${r.startnodenm}→${r.endnodenm}`).join(' | ')})`).join(', ').slice(0, 1500)}`);

const count = new Map(); // 묶인 정류장마다 양쪽에 있는 노선 수
const loose = new Map();
await each(shared, 3, async (s) => {
  const [x, y] = (await Promise.all([get(`route-stops?city=34040&route=${s.a.routeid}`), get(`route-stops?city=34010&route=${s.c.routeid}`)])).map((r) => [...r.items].sort((p, q) => p.nodeord - q.nodeord));
  s.x = x; s.y = y;
  const byOrd = new Map(y.map((n) => [n.nodeord, n]));
  let moved = 0, far = 0;
  for (const n of x) {
    const m = byOrd.get(n.nodeord);
    if (!m) { moved++; continue; }
    if (norm(m.nodenm) !== norm(n.nodenm) && digits(m.nodeid) !== digits(n.nodeid)) { moved++; continue; }
    if (mate.get(n.nodeid) === m.nodeid) count.set(n.nodeid, (count.get(n.nodeid) ?? 0) + 1);
    else {
      far++;
      const d = Math.round(Math.hypot((n.gpslati - m.gpslati) * 111195, (n.gpslong - m.gpslong) * 89000));
      const l = loose.get(n.nodeid) ?? { n, m, d, routes: new Set() };
      l.routes.add(String(s.a.routeno)); loose.set(n.nodeid, l);
    }
  }
  console.log(`  ${s.a.routeno} (${s.k}) ${x[0]?.nodenm} ${x[0]?.nodeid}/${y[0]?.nodeid} → ${x.at(-1)?.nodenm} ${x.at(-1)?.nodeid}/${y.at(-1)?.nodeid}`);
  if (x.length !== y.length || moved || far) console.log(`  ${s.a.routeno} (${s.k}) 정류장 아산 ${x.length} 천안 ${y.length}, 순번이 다른 곳 ${moved}, 앱이 못 묶는 곳 ${far}`);
});
console.log(`${clock()} 같은 노선의 같은 정류장인데 앱이 못 묶는 곳 ${loose.size}곳`);
for (const l of [...loose.values()].sort((p, q) => q.routes.size - p.routes.size).slice(0, 40)) console.log(`  ${l.n.nodenm} ${l.n.nodeid} / ${l.m.nodenm} ${l.m.nodeid} ${l.d}m 짝 ${mate.get(l.n.nodeid) ?? '없음'} / ${mate.get(l.m.nodeid) ?? '없음'} 노선 ${[...l.routes].join(',')}`);

// 양쪽에 있는 노선의 버스
const located = async (s) => {
  const [p, q] = await Promise.all([get(`buses?city=34040&route=${s.a.routeid}&wait=1`), get(`buses?city=34010&route=${s.c.routeid}&wait=1`)]);
  return { asan: p.items, cheonan: q.items };
};
let twice = 0, cars = 0;
const running = [];
await each(shared.filter((s) => s.x?.length && s.y?.length).slice(0, MAX_ROUTES), 3, async (s) => {
  const b = await located(s);
  const both = b.asan.filter((x) => b.cheonan.some((y) => y.vehicleno === x.vehicleno));
  twice += both.length; cars += b.asan.length + b.cheonan.length;
  if (b.asan.length + b.cheonan.length) running.push(s);
  console.log(`  ${s.a.routeno} (${s.k}) 아산 ${b.asan.map((x) => `${x.vehicleno}@${x.nodeord}`).join(' ') || '-'} | 천안 ${b.cheonan.map((x) => `${x.vehicleno}@${x.nodeord}`).join(' ') || '-'}${both.length ? ` ★양쪽에 같은 차 ${both.map((x) => x.vehicleno)}` : ''}`);
});
console.log(`${clock()} 버스 ${cars}대 중 양쪽에 다 나오는 차 ${twice}대`);

// 정류장 화면과 견주기: 지금 다니는 노선이 많이 서는 정류장에서 고르게
const places = [...count].map(([a]) => ({ a, c: mate.get(a), routes: running.filter((s) => s.x.some((n) => n.nodeid === a)) }))
  .filter((p) => p.routes.length).sort((p, q) => q.routes.length - p.routes.length);
const step = Math.max(1, Math.floor(places.length / MAX_PLACES));
let ok = 0, bad = 0;
await each(places.filter((_, i) => i % step === 0).slice(0, MAX_PLACES), 1, async (p) => {
  const [x, y] = await Promise.all([get(`arrivals?city=34040&node=${p.a}&quiet=1&wait=1`), get(`arrivals?city=34010&node=${p.c}&quiet=1&wait=1`)]);
  const all = [...x.items, ...y.items];
  console.log(`${clock()} ${asan.find((s) => s.nodeid === p.a)?.nodenm} ${p.a}/${p.c}: 아산 ${x.items.length}대 천안 ${y.items.length}대`);
  await each(p.routes, 2, async (s) => {
    const b = await located(s);
    const real = [['A', b.asan, s.x, p.a], ['C', b.cheonan, s.y, p.c]].flatMap(([city, buses, stops, node]) => {
      const here = stops.filter((n) => n.nodeid === node).map((n) => n.nodeord);
      const origin = Math.min(...stops.map((n) => n.nodeord));
      return buses.map((v) => ({ city, n: Math.min(...here.map((o) => o - v.nodeord).filter((n) => n > 0)), origin: v.nodeord <= origin })).filter((r) => Number.isFinite(r.n));
    }).sort((m, n) => m.n - n.n);
    const mine = all.filter((a) => digits(a.routeid) === s.k).sort((m, n) => m.arrprevstationcnt - n.arrprevstationcnt);
    if (!real.length && !mine.length) return;
    const first = real.find((r) => !r.origin) ?? real[0];
    const why = !mine.length ? (real.every((r) => r.origin) ? '' : '오는 버스가 정류장 화면에 없음') : !first ? '정류장 화면에만 있음'
      : Math.abs(mine[0].arrprevstationcnt - real[0].n) <= 1 || Math.abs(mine[0].arrprevstationcnt - first.n) <= 1 ? '' : '거리가 다름';
    // 앱(groupArrivals)이 같은 버스로 보고 하나를 숨기는 경우
    const hidden = mine.some((m) => mine.some((n) => m.routeid !== n.routeid && m.arrprevstationcnt === n.arrprevstationcnt && Math.abs(m.arrtime - n.arrtime) < 30));
    if (why) bad++; else ok++;
    console.log(`  ${why ? 'X' : 'o'} ${s.a.routeno} 정류장 [${mine.map((a) => `${a.routeid[0]}${a.arrtime}초/${a.arrprevstationcnt}전${a.notime ? '?' : ''}`).join(' ')}] 버스 [${real.map((r) => `${r.city}${r.n}${r.origin ? '기점' : ''}`).join(' ')}] ${why}${hidden ? ' ★앱이 하나로 합침' : ''}`);
  });
});
console.log(`\n${clock()} 양쪽에 있는 노선: 맞음 ${ok}, 다름 ${bad}`);
