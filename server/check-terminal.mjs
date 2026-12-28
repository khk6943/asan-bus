// 900·910번 종점인 종합터미널. 아산·천안 데이터에 다른 정류장(2357, 2356번)으로 적혀 있어, 앱은 양쪽 도착 정보를 합쳐서 보여준다
// (lib/services/arrival_loader.dart 의 arrivalSources). 합친 것이 두 회사의 실제 버스 위치와 맞는지 본다.
// 위치를 한 번에 4번, 모두 16번 묻는다. 사용: SERVER=https://... node check-terminal.mjs
const get = async (path, tries = 3) => {
  const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) }).catch((e) => e);
  const j = r instanceof Error ? { error: r.message } : await r.json();
  if (r.ok) return j.items;
  if (tries > 1) return get(path, tries - 1);
  throw new Error(`${r.status ?? ''} ${j.error}`);
};
const clock = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(11, 19);
const sides = [['아산', '34040', 'ASB', 'ASB285010125'], ['천안', '34010', 'CAB', 'CAB285010014']];
const routes = [['900', '285000245'], ['910', '285000249']];
for (let round = 0; round < 4; round++) {
  if (round) await new Promise((r) => setTimeout(r, 40_000));
  const seen = await Promise.all(sides.map(async ([name, city, pre, node]) => ({
    name, arrivals: await get(`arrivals?city=${city}&node=${node}&quiet=1&wait=1`),
    lines: await Promise.all(routes.map(async ([no, id]) => {
      const [buses, stops] = await Promise.all([get(`buses?city=${city}&route=${pre}${id}&wait=1`), get(`route-stops?city=${city}&route=${pre}${id}`)]);
      const end = stops.find((s) => s.nodeid === node)?.nodeord;
      return { id, away: buses.map((b) => `${String(b.vehicleno).slice(-4)}:${end - b.nodeord}`) };
    })),
  })));
  console.log(`\n${clock()}`);
  for (const [no, id] of routes) {
    for (const s of seen) {
      const mine = s.arrivals.filter((a) => a.routeid.endsWith(id)).sort((a, b) => a.arrprevstationcnt - b.arrprevstationcnt);
      console.log(`  ${no} ${s.name} 정류장 [${mine.map((a) => `${a.notime ? '시간모름' : `${a.arrtime}초`}/${a.arrprevstationcnt}전`).join(' ')}] 실제 버스(남은 정류장) [${s.lines.find((l) => l.id === id).away.join(' ')}]`);
    }
  }
}
