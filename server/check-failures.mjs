// 처음 여는 정류장이 얼마나 자주, 왜 실패하는지 잰다. 하나씩 열 때와 즐겨찾기처럼 한꺼번에 열 때를 비교한다.
// 사용: SERVER=https://... node check-failures.mjs
const get = async (path) => {
  const t = Date.now();
  try {
    const r = await fetch(`${process.env.SERVER}/v1/${path}`, { signal: AbortSignal.timeout(50000) });
    const text = await r.text();
    let j = {};
    try { j = JSON.parse(text); } catch { j = { error: text.slice(0, 60) }; }
    return { status: r.status, ms: Date.now() - t, items: j.items, age: j.age, why: j.error };
  } catch (e) { return { status: 0, ms: Date.now() - t, why: String(e) }; }
};
const stops = (await get('stops?city=34010')).items;
const costco = stops.filter((s) => String(s.nodeno) === '2327');
console.log('2327:', JSON.stringify(costco));
const start = Math.floor(Math.random() * stops.length);
const pick = Array.from({ length: 34 }, (_, i) => stops[(start + i * 71) % stops.length]);
const arr = (s) => get(`arrivals?city=34010&node=${s.nodeid}&quiet=1`);
const routes = (s) => get(`stop-routes?city=34010&node=${s.nodeid}`);
const show = (label, rs) => {
  const bad = rs.filter((r) => r.status !== 200);
  const ms = rs.map((r) => r.ms).sort((a, b) => a - b);
  console.log(`${label}: 실패 ${bad.length}/${rs.length}, 중간 ${ms[ms.length >> 1]}ms, 최대 ${ms.at(-1)}ms`,
    bad.map((r) => `${r.status} ${r.why} ${r.ms}ms`).join(' | '));
};
for (const s of costco) show('코스트코', [await arr(s), await routes(s)]);
const one = [];
for (const s of pick.slice(0, 8)) one.push(await arr(s));
show('하나씩 8곳', one);
for (const [a, b] of [[8, 16], [16, 24]]) show('한꺼번에 8곳', await Promise.all(pick.slice(a, b).map(arr)));
show('한꺼번에 5곳 (도착+노선)', await Promise.all(pick.slice(24, 29).flatMap((s) => [arr(s), routes(s)])));
