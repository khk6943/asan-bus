// 아산·천안 데이터에 같이 있는 정류장 전부를 본다. 앱이 잘 묶는지, 정류장 화면과 실제 버스 위치가 맞는지.
// 사용: SERVER=https://... STOPS=0-60:300 node check-shared-all.mjs  (0-330/6:300이면 여섯 곳마다 하나씩. STOPS: 몇 번째부터 몇 번째 앞까지. 비우면 묶인 것만 보고 위치는 묻지 않는다)
// 위치는 노선마다 45초 동안 다시 쓰고, 버스가 없는 노선은 10분 동안 다시 묻지 않는다. 콜론 뒤의 수만큼 물으면 멈춘다.
import { readFileSync } from 'node:fs';

const LIMIT = Number(process.env.STOPS?.split(':')[1] || 1500);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let slot = 0;
const get = async (path, tries = 3) => {
  // 서버는 한 곳에서 1분에 240번까지만 받는다
  slot = Math.max(Date.now(), slot + 290);
  await sleep(slot - Date.now());
  const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) }).catch((e) => e);
  const j = r instanceof Error ? { error: r.message } : await r.json();
  if (r.ok) return j;
  if (tries > 1) { await sleep(1500); return get(path, tries - 1); }
  throw new Error(`${r.status ?? ''} ${j.error}`);
};
const each = async (list, n, f) => {
  const left = [...list];
  await Promise.all(Array.from({ length: n }, async () => { while (left.length) await f(left.shift()); }));
};
const clock = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(11, 19);
const digits = (id) => String(id).replace(/^[A-Z]+/, '');
const norm = (s) => String(s).replace(/\s/g, '');
const cityOf = (id) => (String(id).startsWith('ASB') ? '34040' : '34010');
const meters = (a, c) => Math.hypot((a.gpslati - c.gpslati) * 111195, (a.gpslong - c.gpslong) * 111195 * Math.cos(a.gpslati * Math.PI / 180));

const [asan, cheonan, ra, rc] = (await Promise.all([get('stops?city=34040'), get('stops?city=34010'), get('routes?city=34040'), get('routes?city=34010')])).map((x) => x.items);
// 앱(lib/services/stop_merger.dart)과 같은 규칙. 예외로 적어 둔 쌍은 그 파일에서 읽는다.
const dart = readFileSync(new URL('../lib/services/stop_merger.dart', import.meta.url), 'utf8');
const listed = (name) => new Set(dart.split(`const ${name} = {`)[1].split('};')[0].match(/ASB\d+\|CAB\d+/g));
const sames = listed('_same'), acrosses = listed('_across');
const near = [];
for (const a of asan) for (const c of cheonan) {
  if (Math.abs(a.gpslati - c.gpslati) > 0.001) continue;
  const d = meters(a, c), pair = `${a.nodeid}|${c.nodeid}`;
  if (acrosses.has(pair)) continue;
  const sure = sames.has(pair) || digits(a.nodeid) === digits(c.nodeid);
  if (sure ? d <= 100 : d <= 15 || (d <= 30 && norm(a.nodenm) === norm(c.nodenm))) near.push({ a, c, d, rank: sure ? -1 : d });
}
const mate = new Map();
const pairs = [];
for (const p of near.sort((x, y) => x.rank - y.rank)) if (!mate.has(p.a.nodeid) && !mate.has(p.c.nodeid)) { mate.set(p.a.nodeid, p.c.nodeid); mate.set(p.c.nodeid, p.a.nodeid); pairs.push(p); }

// id의 숫자가 같으면 공공데이터에서도 같은 정류장이다. 앱은 거리와 이름으로 묶으므로 둘을 견준다.
const cBy = new Map(cheonan.map((c) => [digits(c.nodeid), c]));
const same = asan.filter((a) => cBy.has(digits(a.nodeid)));
const odd = pairs.filter((p) => digits(p.a.nodeid) !== digits(p.c.nodeid));
const missed = same.filter((a) => mate.get(a.nodeid) !== cBy.get(digits(a.nodeid)).nodeid);
console.log(`${clock()} 앱이 묶는 정류장 ${pairs.length}쌍, id 숫자가 같은 정류장 ${same.length}쌍`);
console.log(`id 숫자가 다른데 묶은 곳 ${odd.length}: `);
for (const p of odd) console.log(`  ${p.a.nodenm} ${p.a.nodeid} ${p.a.nodeno ?? ''} / ${p.c.nodenm} ${p.c.nodeid} ${p.c.nodeno ?? ''} ${Math.round(p.d)}m`);
console.log(`id 숫자가 같은데 못 묶은 곳 ${missed.length}: `);
for (const a of missed) { const c = cBy.get(digits(a.nodeid)); console.log(`  ${a.nodenm} / ${c.nodenm} ${a.nodeid} ${a.nodeno ?? ''}/${c.nodeno ?? ''} ${Math.round(meters(a, c))}m 짝 ${mate.get(a.nodeid) ?? '없음'} / ${mate.get(c.nodeid) ?? '없음'}`); }

// 묶은 두 정류장이 길 건너편은 아닌지, 거기 서는 버스들이 가는 방향(북쪽이 0도)으로 견준다.
if (!process.env.STOPS) {
  const lists = new Map(), ways = new Map();
  const stopsOf = (id) => { if (!lists.has(id)) lists.set(id, get(`route-stops?city=${cityOf(id)}&route=${id}`).then((r) => r.items.sort((m, n) => m.nodeord - n.nodeord))); return lists.get(id); };
  const heading = (stop) => {
    if (!ways.has(stop.nodeid)) ways.set(stop.nodeid, (async () => {
      const out = [];
      for (const r of (await get(`stop-routes?city=${cityOf(stop.nodeid)}&node=${stop.nodeid}`)).items.slice(0, 6)) {
        const l = await stopsOf(r.routeid), i = l.findIndex((s) => s.nodeid === stop.nodeid);
        if (i < 0) continue;
        const u = l[Math.max(0, i - 1)], v = l[Math.min(l.length - 1, i + 1)];
        out.push({ no: r.routeno, deg: Math.round((Math.atan2((v.gpslong - u.gpslong) * 0.8, v.gpslati - u.gpslati) * 180 / Math.PI + 360) % 360) });
      }
      return out;
    })());
    return ways.get(stop.nodeid);
  };
  const apart = (h, k) => { const d = h.flatMap((x) => k.map((y) => { const g = Math.abs(x.deg - y.deg) % 360; return Math.min(g, 360 - g); })).sort((x, y) => x - y); return d.length ? d[Math.floor(d.length / 2)] : null; };
  const say = (h) => h.map((x) => `${x.no}:${x.deg}`).join(' ') || '노선 없음';
  let fine = 0, blank = 0;
  console.log('\n묶었는데 버스가 가는 방향이 다른 곳');
  await each(pairs, 5, async (p) => {
    try {
      const [h, k] = await Promise.all([heading(p.a), heading(p.c)]), g = apart(h, k);
      if (g === null) return void blank++;
      if (g <= 60) return void fine++;
      const other = async (stop, list) => (await Promise.all(list.filter((c) => c.nodeid !== p.a.nodeid && c.nodeid !== p.c.nodeid && meters(stop, c) < 60).map(async (c) => `${c.nodenm} ${c.nodeid} ${Math.round(meters(stop, c))}m [${say(await heading(c))}] 짝 ${mate.get(c.nodeid) ?? '없음'}`))).join(', ') || '없음';
      console.log(`  ${g}도 ${p.a.nodenm} ${p.a.nodeid} [${say(h)}] / ${p.c.nodenm} ${p.c.nodeid} [${say(k)}] ${Math.round(p.d)}m\n      아산 쪽에 가까운 천안: ${await other(p.a, cheonan)}\n      천안 쪽에 가까운 아산: ${await other(p.c, asan)}`);
    } catch (e) { console.log(`  ${p.a.nodenm} ${p.a.nodeid} 실패 ${e.message}`); }
  });
  console.log(`방향이 같은 곳 ${fine}, 한쪽에 노선이 없는 곳 ${blank}`);
  console.log('\n묶지 않았지만 60m 안에서 같은 방향인 곳');
  const rest = asan.flatMap((a) => cheonan.filter((c) => Math.abs(a.gpslati - c.gpslati) < 0.0006 && meters(a, c) < 60 && mate.get(a.nodeid) !== c.nodeid && !(mate.has(a.nodeid) && mate.has(c.nodeid))).map((c) => ({ a, c })));
  await each(rest.concat(missed.map((a) => ({ a, c: cBy.get(digits(a.nodeid)) }))), 5, async (p) => {
    const [h, k] = await Promise.all([heading(p.a), heading(p.c)]).catch(() => [[], []]), g = apart(h, k);
    if (g !== null && g <= 60) console.log(`  ${p.a.nodenm} ${p.a.nodeid} [${say(h)}] 짝 ${mate.get(p.a.nodeid) ?? '없음'} / ${p.c.nodenm} ${p.c.nodeid} [${say(k)}] 짝 ${mate.get(p.c.nodeid) ?? '없음'} ${Math.round(meters(p.a, p.c))}m`);
  });
}

// 가까운 정류장끼리 이어서 보면 같은 노선의 위치를 다시 쓸 수 있다
pairs.sort((p, q) => Math.floor(p.a.gpslong * 100) - Math.floor(q.a.gpslong * 100) || p.a.gpslati - q.a.gpslati);
if (process.env.STOPS) {
  const [range, step = 1] = process.env.STOPS.split(':')[0].split('/');
  const [from, to] = range.split('-').map(Number);
  let asked = 0;
  const seen = new Map(), stopsOf = new Map();
  const busesOf = async (id, maxAge = 45_000) => {
    const hit = seen.get(id);
    if (hit && Date.now() - hit.at < (hit.items.length ? maxAge : 600_000)) return hit.items;
    if (asked >= LIMIT) throw new Error('위치를 물을 몫을 다 씀');
    asked++;
    const items = (await get(`buses?city=${cityOf(id)}&route=${id}&wait=1`)).items;
    seen.set(id, { at: Date.now(), items });
    return items;
  };
  const known = new Map([...ra, ...rc].map((r) => [r.routeid, r]));
  const look = async (p, only, maxAge) => {
    const [x, y, sx, sy] = await Promise.all([
      get(`arrivals?city=34040&node=${p.a.nodeid}&quiet=1&wait=1`), get(`arrivals?city=34010&node=${p.c.nodeid}&quiet=1&wait=1`),
      get(`stop-routes?city=34040&node=${p.a.nodeid}`), get(`stop-routes?city=34010&node=${p.c.nodeid}`)]);
    const all = [...x.items, ...y.items];
    const ids = [...new Set([...sx.items, ...sy.items, ...all].map((r) => r.routeid))].filter((id) => !only || only.includes(digits(id)));
    const real = new Map(), failed = new Set();
    await each(ids, 4, async (id) => {
      try {
        const buses = await busesOf(id, maxAge);
        if (!buses.length) return;
        if (!stopsOf.has(id)) stopsOf.set(id, (await get(`route-stops?city=${cityOf(id)}&route=${id}`)).items);
        const stops = stopsOf.get(id), node = id.startsWith('ASB') ? p.a.nodeid : p.c.nodeid;
        const here = stops.filter((s) => s.nodeid === node).map((s) => s.nodeord), origin = Math.min(...stops.map((s) => s.nodeord));
        const l = real.get(digits(id)) ?? [];
        for (const b of buses) { const n = Math.min(...here.map((o) => o - b.nodeord).filter((k) => k > 0)); if (Number.isFinite(n)) l.push({ n, car: String(b.vehicleno).slice(-4), origin: b.nodeord <= origin }); }
        real.set(digits(id), l.sort((m, n) => m.n - n.n));
      } catch (e) { failed.add(digits(id)); why.set(e.message, (why.get(e.message) ?? 0) + 1); }
    });
    return [...new Set(ids.map(digits))].map((k) => {
      const mine = all.filter((a) => digits(a.routeid) === k).sort((m, n) => m.arrprevstationcnt - n.arrprevstationcnt), r = real.get(k) ?? [];
      const no = known.get(`ASB${k}`)?.routeno ?? known.get(`CAB${k}`)?.routeno ?? mine[0]?.routeno;
      const text = `${no} (${k}) 정류장 [${mine.map((a) => `${a.arrtime}초/${a.arrprevstationcnt}전${a.notime ? '?' : ''}`).join(' ')}] 버스 [${r.map((v) => `${v.car}:${v.n}${v.origin ? '기점' : ''}`).join(' ')}]`;
      if (failed.has(k)) return { k, text, kind: '못 잼' };
      if (!mine.length && !r.some((v) => !v.origin)) return { k, text, kind: '버스 없음' };
      const close = Math.min(mine[0]?.arrtime ?? 9999, 9999) <= 420 || (r[0]?.n ?? 99) <= 4;
      const says = !mine.length ? '빠짐' : !r.length ? '위치에 없음'
        : r.some((v) => Math.abs(v.n - mine[0].arrprevstationcnt) <= 1) && mine[0].arrprevstationcnt <= (r.find((v) => !v.origin)?.n ?? r[0].n) + 1 ? '' : mine[0].arrprevstationcnt > r[0].n ? '정류장이 더 멀다고 함' : '정류장이 더 가깝다고 함';
      const mark = mine[0]?.notime && says ? ' (시간 확인 중으로 표시)' : '';
      return { k, text, kind: says ? '다름' : '맞음', says: `${says}${mark}${close ? ' [곧 올 버스]' : ''}` };
    });
  };
  const why = new Map(), sum = {};
  const add = (k, n = 1) => { sum[k] = (sum[k] ?? 0) + n; };
  const list = pairs.slice(from, to).filter((_, i) => i % Number(step) === 0);
  console.log(`\n${clock()} ${from}~${from + list.length}번째 정류장`);
  await each(list, 2, async (p) => {
    try {
      const rows = await look(p);
      add('정류장');
      const byNo = Object.values(Object.groupBy(rows.filter((r) => r.kind !== '버스 없음'), (r) => r.text.split(' ')[0])).filter((l) => l.length > 1);
      const lines = [];
      if (byNo.length) lines.push(`    번호가 같은 다른 노선이 함께 옴: ${byNo.map((l) => l.map((r) => r.text).join(' | ')).join(' / ')}`);
      const wrong = rows.filter((r) => r.kind === '다름');
      for (const r of rows) add(r.kind);
      if (wrong.length) {
        // 받은 때가 달라서 어긋난 것인지 새로 받아 다시 본다
        const again = await look(p, wrong.map((r) => r.k), 5_000);
        for (const w of wrong) {
          const r = again.find((q) => q.k === w.k);
          if (!r || r.kind !== '다름') { add('다시 보니 괜찮음'); continue; }
          add(`계속 다름: ${r.says}`);
          lines.push(`    X ${r.says}: ${w.text} → 다시 ${r.text.slice(r.text.indexOf('정류장'))}`);
        }
      }
      if (lines.length) console.log(`${clock()} ${p.a.nodenm} / ${p.c.nodenm} ${p.a.nodeid} ${p.c.nodeid}\n${lines.join('\n')}`);
    } catch (e) { add('못 본 정류장'); console.log(`${clock()} ${p.a.nodenm} ${p.a.nodeid} 실패 ${e.message}`); }
  });
  console.log(`\n${clock()} 위치 ${asked}번 물음. ${JSON.stringify(sum)} 못 잰 까닭 ${JSON.stringify(Object.fromEntries(why))}`);
}
