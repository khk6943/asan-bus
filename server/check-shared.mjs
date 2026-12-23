// 아산·천안 데이터에 같이 있는 노선(900, 910)이 양쪽에서 같은 버스를 말하는지 본다.
const get = async (path) => {
  const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) });
  const j = await r.json();
  if (!r.ok) throw new Error(`${r.status} ${j.error}`);
  return j.items;
};
const [asan, cheonan] = await Promise.all(['34040', '34010'].map((c) => get(`routes?city=${c}`)));
const digits = (id) => String(id).replace(/^[A-Z]+/, '');
const shared = asan.map((a) => [a, cheonan.find((c) => digits(c.routeid) === digits(a.routeid))]).filter(([, c]) => c);
const byNo = asan.filter((a) => cheonan.some((c) => String(c.routeno) === String(a.routeno)) && !shared.some(([s]) => s === a));
console.log('번호만 같은 노선', byNo.map((r) => `${r.routeno} ${r.routeid} ${r.startnodenm}→${r.endnodenm}`).join(' | '));
const show = (l) => l.map((b) => `${b.vehicleno}@${b.nodeord}`).join(' ');
await Promise.all(shared.map(async ([a, c]) => {
  const out = [`\n== ${a.routeno} ${digits(a.routeid)} 아산: ${a.startnodenm}→${a.endnodenm} ${a.startvehicletime}~${a.endvehicletime} / 천안: ${c.startnodenm}→${c.endnodenm} ${c.startvehicletime}~${c.endvehicletime}`];
  const [sa, sc] = await Promise.all([get(`route-stops?city=34040&route=${a.routeid}`), get(`route-stops?city=34010&route=${c.routeid}`)]);
  const of = new Map(sc.map((s) => [s.nodeord, s]));
  const far = sa.filter((s) => { const o = of.get(s.nodeord); return !o || Math.hypot((s.gpslati - o.gpslati) * 111000, (s.gpslong - o.gpslong) * 89000) > 60; });
  out.push(`정류장 ${sa.length}/${sc.length}, 자리가 다른 순번 ${far.length}: ${far.slice(0, 8).map((s) => `${s.nodeord} ${s.nodenm}/${of.get(s.nodeord)?.nodenm}`).join(', ')}`);
  for (let i = 0; i < 3; i++) {
    const [ba, bc] = await Promise.all([get(`buses?city=34040&route=${a.routeid}&wait=1`), get(`buses?city=34010&route=${c.routeid}&wait=1`)]);
    out.push(`버스 아산 [${show(ba)}] 천안 [${show(bc)}]`);
    for (const b of [...ba, ...bc].slice(0, 3)) {
      const x = sa.find((s) => s.nodeord === b.nodeord + 4), y = of.get(b.nodeord + 4);
      if (!x || !y) continue;
      const [ra, rc] = await Promise.all([get(`arrivals?city=34040&node=${x.nodeid}&wait=1`), get(`arrivals?city=34010&node=${y.nodeid}&wait=1`)]);
      const f = (l, id) => l.filter((q) => digits(q.routeid) === digits(id)).map((q) => `${q.routeid.slice(0, 3)} ${q.arrtime}초/${q.arrprevstationcnt}전`).join(', ');
      out.push(`  순번 ${x.nodeord} ${x.nodenm} ${x.nodeid}/${y.nodeid}: 아산 [${f(ra, a.routeid)}] 천안 [${f(rc, a.routeid)}]`);
    }
    await new Promise((r) => setTimeout(r, 20000));
  }
  console.log(out.join('\n'));
}));
