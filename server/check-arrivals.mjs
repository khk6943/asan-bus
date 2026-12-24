// 지금 달리는 버스를 찾아서, 그 버스가 곧 설 정류장의 도착 정보에 그 노선이 나오는지 도시별로 확인한다.
// 사용: SERVER=https://... node check-arrivals.mjs
const get = async (path) => {
  const r = await fetch(`${process.env.SERVER}/v1/${path}`);
  const j = await r.json();
  if (!r.ok) throw new Error(`${path}: ${r.status} ${j.error}`);
  return j.items;
};

for (const [city, name] of [['34040', '아산'], ['34010', '천안']]) {
  const routes = (await get(`routes?city=${city}`)).sort((a, b) => String(a.routeid).localeCompare(b.routeid));
  const prefixes = {};
  for (const s of await get(`stops?city=${city}`)) prefixes[s.nodeid.slice(0, 6)] = (prefixes[s.nodeid.slice(0, 6)] ?? 0) + 1;
  console.log(`\n== ${name}: 노선 ${routes.length}개, 정류장 id 앞자리`, JSON.stringify(prefixes));
  // 목록에서 고르게 24개 노선
  const sample = routes.filter((_, i) => i % Math.ceil(routes.length / 24) === 0);
  let running = 0, checked = 0, found = 0;
  await Promise.all([0, 1, 2].map(async (lane) => {
    for (const r of sample.filter((_, i) => i % 3 === lane)) {
      try {
        const buses = await get(`buses?city=${city}&route=${r.routeid}`);
        if (!buses.length) continue;
        running++;
        const stops = (await get(`route-stops?city=${city}&route=${r.routeid}`)).sort((a, b) => a.nodeord - b.nodeord);
        const bus = buses.find((b) => stops.some((s) => s.nodeord >= b.nodeord + 4)) ?? buses[0];
        const target = stops.find((s) => s.nodeord >= bus.nodeord + 4);
        if (!target) continue;
        const arr = await get(`arrivals?city=${city}&node=${target.nodeid}&quiet=1`);
        checked++;
        const hit = arr.find((a) => a.routeid === r.routeid);
        if (hit) found++;
        console.log(`${r.routeno} (${r.routeid}) 버스 ${buses.length}대, 순번 ${bus.nodeord}/${stops.length} → ${target.nodenm} ${target.nodeid}: ` +
          (hit ? `나옴 ${hit.arrtime}초 ${hit.arrprevstationcnt}정류장 전` : `안 나옴 (도착 ${arr.length}건: ${[...new Set(arr.map((a) => a.routeno))].join(',')})`));
      } catch (e) { console.log(`${r.routeno}: ${e.message}`); }
    }
  }));
  console.log(`${name}: 달리는 노선 ${running}/${sample.length}, 도착 정보에 나옴 ${found}/${checked}`);
}
