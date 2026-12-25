// 지나간 버스가 도착 정보에 얼마나 남아 있는지 잰다. 달리는 버스마다 두 정류장 앞을 정해 도착 정보와 버스 위치를 함께 지켜본다.
// 사용: SERVER=https://... node check-passed.mjs
const city = process.env.CITY ?? '34010';
const minutes = Number(process.env.MINUTES ?? 5);
const get = async (path) => {
  const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) });
  const j = await r.json();
  if (!r.ok) throw new Error(`${r.status} ${j.error}`);
  return j;
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const clock = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(11, 19);

const routes = (await get(`routes?city=${city}`)).items;
const isFirst = (r) => (process.env.ROUTES ?? '14').split(',').includes(String(r.routeno));
const rest = routes.filter((r) => !isFirst(r));
const start = Math.floor(Math.random() * rest.length);
const order = [...routes.filter(isFirst), ...rest.map((_, i) => rest[(start + i * 7) % rest.length])];
const targets = [];
for (const r of order) {
  if (targets.length >= 10) break;
  try {
    const buses = (await get(`buses?city=${city}&route=${r.routeid}&wait=1`)).items;
    if (!buses.length) continue;
    const stops = (await get(`route-stops?city=${city}&route=${r.routeid}`)).items.sort((a, b) => a.nodeord - b.nodeord);
    for (const bus of buses.slice(0, 2)) {
      const target = stops.find((s) => s.nodeord >= bus.nodeord + 2);
      if (target && target.nodeord < stops.at(-1).nodeord - 3) targets.push({ r, bus, target });
    }
  } catch (e) { console.log(`${r.routeno}: ${e.message}`); }
}
console.log(clock(), '지켜보는 버스', targets.length);

let polls = 0, wrong = 0; // 실제 가장 가까운 버스보다 더 가깝다고 한 답
const end = Date.now() + minutes * 60_000;
await Promise.all(targets.map(async ({ r, bus, target }) => {
  const lines = [`\n== ${r.routeno} (${r.routeid}) ${bus.vehicleno} → ${target.nodenm} ${target.nodeid} 순번 ${target.nodeord}`];
  let passedAt = 0;
  while (Date.now() < end && !(passedAt && Date.now() - passedAt > 240_000)) {
    try {
      const [arr, loc] = await Promise.all([
        get(`arrivals?city=${city}&node=${target.nodeid}&quiet=1&wait=1`), get(`buses?city=${city}&route=${r.routeid}&wait=1`),
      ]);
      const mine = loc.items.find((b) => b.vehicleno === bus.vehicleno);
      if (mine && mine.nodeord >= target.nodeord && !passedAt) passedAt = Date.now();
      const shown = arr.items.filter((a) => a.routeid === r.routeid).map((a) => `${a.arrtime}초/${a.arrprevstationcnt}전`).join(', ');
      lines.push(`${clock()} 도착(${arr.age}초 전) [${shown}]  위치(${loc.age}초 전) ${loc.items.map((b) => (b === mine ? '*' : '') + b.nodeord).join(',')}` +
        (passedAt ? `  지난 지 ${Math.round((Date.now() - passedAt) / 1000)}초` : ''));
      const told = Math.min(...arr.items.filter((a) => a.routeid === r.routeid).map((a) => a.arrprevstationcnt));
      const real = Math.min(...loc.items.map((b) => target.nodeord - b.nodeord).filter((n) => n > 0));
      polls++;
      if (told < real) { wrong++; lines.push(`틀림: ${told}정류장 전이라고 함, 실제 ${real}`); }
      // 고칠 방법을 실제 답으로 시험해 볼 수 있게 원본도 남긴다
      lines.push('RAW ' + JSON.stringify({ t: clock(), route: r.routeid, stop: target.nodeord, vehicle: bus.vehicleno, arrivals: arr.items.filter((a) => a.routeid === r.routeid), buses: loc.items.map((b) => [b.vehicleno, b.nodeord]) }));
    } catch (e) { lines.push(`${clock()} ${e.message}`); }
    await sleep(16_000);
  }
  console.log(lines.join('\n'));
}));
console.log(`\n지나간 버스가 남은 답: ${wrong}/${polls}`);
