// 아산·천안 데이터에 같이 있는 정류장에서, 정류장 화면(도착 정보)과 노선 화면(버스 위치)이 맞는지 앱과 같은 방법으로 견준다.
// 사용: SERVER=https://... node check-shared-stops.mjs
const get = async (path) => {
  for (let i = 0; ; i++) {
    const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) });
    const j = await r.json();
    if (r.ok) return j;
    if (i === 2) throw new Error(`${r.status} ${j.error}`);
    await sleep(3000);
  }
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const clock = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(11, 19);
const each = async (list, n, f) => {
  const left = [...list];
  await Promise.all(Array.from({ length: n }, async () => { while (left.length) await f(left.shift()).catch((e) => console.log(`실패 ${e.message}`)); }));
};
const digits = (id) => String(id).replace(/^[A-Z]+/, '');
const norm = (s) => String(s).replace(/\s/g, '');
const cities = { ASB: '34040', CAB: '34010' };
const cityOf = (id) => cities[String(id).slice(0, 3)];

const [asan, cheonan, ra, rc] = await Promise.all([get('stops?city=34040'), get('stops?city=34010'), get('routes?city=34040'), get('routes?city=34010')]).then((l) => l.map((x) => x.items));
const has = new Set([...ra, ...rc].map((r) => r.routeid));
const pairs = [];
for (const a of asan) {
  let best;
  for (const c of cheonan) {
    const d = Math.hypot((a.gpslati - c.gpslati) * 111000, (a.gpslong - c.gpslong) * 89000);
    if (d <= 15 || (d <= 30 && norm(a.nodenm) === norm(c.nodenm))) if (!best || d < best.d) best = { a, c, d };
  }
  if (best) pairs.push(best);
}
console.log(`${clock()} 겹치는 정류장 ${pairs.length}곳`);
const picked = [];
await each([...pairs].sort(() => Math.random() - 0.5).slice(0, 30), 4, async (p) => {
  const [x, y] = await Promise.all([get(`stop-routes?city=34040&node=${p.a.nodeid}`), get(`stop-routes?city=34010&node=${p.c.nodeid}`)]);
  if (x.items.length && y.items.length) picked.push({ ...p, routes: [...new Set([...x.items, ...y.items].map((r) => r.routeid))] });
});
console.log(`둘 다 버스가 서는 곳 ${picked.length}곳 가운데 10곳을 본다`);

const compare = async (p) => {
  const [x, y] = await Promise.all([get(`arrivals?city=34040&node=${p.a.nodeid}&quiet=1&wait=1`), get(`arrivals?city=34010&node=${p.c.nodeid}&quiet=1&wait=1`)]);
  const arrivals = [...x.items, ...y.items];
  const keys = [...new Set([...p.routes, ...arrivals.map((a) => a.routeid)].map(digits))];
  const rows = [];
  await each(keys, 3, async (k) => {
    const real = [];
    for (const pre of ['ASB', 'CAB'].filter((q) => has.has(q + k))) {
      const id = pre + k, city = cityOf(id), node = pre === 'ASB' ? p.a.nodeid : p.c.nodeid;
      const [buses, stops] = await Promise.all([get(`buses?city=${city}&route=${id}&wait=1`), get(`route-stops?city=${city}&route=${id}`)]);
      const here = stops.items.filter((s) => s.nodeid === node).map((s) => s.nodeord);
      for (const b of buses.items) {
        const left = here.map((o) => o - b.nodeord).filter((n) => n > 0);
        if (left.length) real.push({ pre, n: Math.min(...left), atOrigin: b.nodeord <= 1 });
      }
    }
    real.sort((a, b) => a.n - b.n);
    const mine = arrivals.filter((a) => digits(a.routeid) === k).sort((a, b) => a.arrprevstationcnt - b.arrprevstationcnt);
    const no = mine[0]?.routeno ?? [...ra, ...rc].find((r) => digits(r.routeid) === k)?.routeno;
    if (!mine.length && !real.length) return rows.push({ no, k, ok: true, empty: true });
    const gap = mine.length && real.length ? mine[0].arrprevstationcnt - real[0].n : null;
    const why = gap !== null ? (Math.abs(gap) <= 1 ? '' : gap < 0 ? '정류장 화면이 더 가깝다고 함' : '정류장 화면이 더 멀다고 함')
      : mine.length ? '정류장 화면에만 있음' : real.every((r) => r.atOrigin) ? '' : '노선 화면에만 있음';
    rows.push({ no, k, ok: !why, why, mine: mine.map((a) => `${a.routeid.slice(0, 1)}${a.arrtime}초/${a.arrprevstationcnt}전`).join(' '), real: real.map((r) => `${r.pre[0]}${r.n}`).join(',') });
  });
  return rows;
};
let ok = 0, empty = 0, bad = 0, still = 0;
await each(picked.slice(0, 10), 1, async (p) => {
  const rows = await compare(p);
  ok += rows.filter((r) => r.ok && !r.empty).length; empty += rows.filter((r) => r.empty).length;
  const wrong = rows.filter((r) => !r.ok);
  const lines = [`\n${clock()} ${p.a.nodenm} / ${p.c.nodenm} (${p.a.nodeid} ${p.c.nodeid}, ${Math.round(p.d)}m) 노선 ${rows.length}`];
  for (const r of rows.filter((q) => !q.empty)) lines.push(`  ${r.ok ? 'o' : 'X'} ${r.no} (${r.k}) 정류장 [${r.mine}] 노선 [${r.real}] ${r.why ?? ''}`);
  if (wrong.length) {
    // 받은 때가 조금 달라서 어긋난 것인지 20초 뒤에 다시 본다
    await sleep(20000);
    const again = await compare(p);
    for (const w of wrong) {
      bad++;
      const r = again.find((q) => q.k === w.k);
      if (r && !r.ok) still++;
      lines.push(`    20초 뒤 ${w.no}: ${r?.ok ? '맞음' : '여전히 다름'} [${r?.mine ?? ''}] [${r?.real ?? ''}]`);
    }
  }
  console.log(lines.join('\n'));
});
console.log(`\n${clock()} 맞음 ${ok}, 양쪽 다 오는 버스 없음 ${empty}, 다름 ${bad} (20초 뒤에도 다름 ${still})`);
