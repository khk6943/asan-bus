// 처음 여는 정류장의 노선 목록과, 미리 받아 두는 정류장이 얼마나 빨리 열리는지 잰다. 3분 넘게 걸린다(미리 받기를 기다린다).
// 사용: SERVER=https://... node check-speed.mjs
const get = async (path) => {
  const t = Date.now();
  const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) });
  const j = await r.json();
  return { ok: r.ok, ms: Date.now() - t, items: j.items ?? [], age: j.age, stale: j.stale, why: j.error };
};
const show = (label, rs) => {
  const ms = rs.map((r) => r.ms).sort((a, b) => a - b);
  console.log(`${label}: 실패 ${rs.filter((r) => !r.ok).length}/${rs.length}, 중간 ${ms[ms.length >> 1]}ms, 최대 ${ms.at(-1)}ms`);
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const cities = ['34040', '34010'];
const picked = [];
for (const city of cities) {
  const stops = (await get(`stops?city=${city}`)).items;
  // 뒤에 다시 열어 볼 곳은 버스가 많은 정류장으로 고른다
  const busy = stops.filter((s) => /터미널|온양온천역|천안역|두정역|시청/.test(s.nodenm));
  const any = (list) => list.splice(Math.floor(Math.random() * list.length), 1)[0].nodeid;
  for (let i = 0; i < 4; i++) picked.push({ city, node: any(stops) }, { city, node: any(busy) });
}
// 뒤의 절반은 나중에 다시 열어 볼 정류장이다. 앱처럼 열어서(quiet 없이) 미리 받게 한다.
const later = picked.filter((_, i) => i % 2);
const first = [];
for (const s of picked) first.push(await get(`arrivals?city=${s.city}&node=${s.node}${later.includes(s) ? '' : '&quiet=1'}`));
show('도착 정보, 처음 열 때', first);

const lists = [];
let same = 0, compared = 0;
for (const s of picked) {
  const path = `stop-routes?city=${s.city}&node=${s.node}`;
  const a = await get(path);
  lists.push(a);
  if (!a.stale) continue; // 모아 둔 목록으로 답한 것만 진짜 목록과 견준다
  const b = await get(path + '&wait=1');
  const ids = (r) => r.items.map((x) => x.routeid).sort().join();
  compared++;
  if (ids(a) === ids(b)) same++; else console.log('다름', s.node, ids(a), '|', ids(b));
}
show('노선 목록, 처음 열 때', lists);
console.log(`모아 둔 목록과 진짜 목록이 같음: ${same}/${compared}`);

await sleep(200_000);
const again = await Promise.all(later.map((s) => get(`arrivals?city=${s.city}&node=${s.node}&quiet=1`)));
show('도착 정보, 200초 뒤 다시 열 때', again);
console.log('나이(초):', again.map((r) => r.age).join(' '));
// 갖고 있던 정보로 준 첫 답에, 새 정보와 위치로 맞춘 답에는 없는 가까운 버스가 남아 있는지 센다
const full = await Promise.all(later.map((s) => get(`arrivals?city=${s.city}&node=${s.node}&wait=1&quiet=1`)));
const near = (r) => r.items.filter((a) => a.arrtime <= 420 && !a.notime).map((a) => a.routeid);
let buses = 0;
const left = again.flatMap((r, i) => { const now = new Set(full[i].items.map((a) => a.routeid)); buses += near(r).length; return near(r).filter((id) => !now.has(id)).map((id) => `${later[i].node} ${id}`); });
console.log(`첫 답의 7분 안 버스 ${buses}대 가운데 맞춘 답에는 없는 버스 ${left.length}대`, left.join(' | '));
