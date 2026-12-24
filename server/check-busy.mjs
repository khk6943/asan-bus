// 버스가 많이 서는 정류장을 앱처럼 열어 보고(처음 답 → wait=1 답), 곧 온다는 버스를 노선 화면의 버스 위치와 견준다.
// 하루 사용량을 아끼려고 7분 안에 온다는 노선만 본다. 위치를 정류장마다 10~20번 묻는다.
// 사용: SERVER=https://... STOPS=CAB285010125,... node check-busy.mjs
const stops = (process.env.STOPS || 'CAB285010125,CAB285010014,CAB285000686,CAB285000656,CAB285010023,ASB288000742,ASB288000739,ASB288000351').split(',');
const get = async (path) => {
  const from = Date.now();
  const r = await fetch(`${process.env.SERVER}/v1/${path}&quiet=1`, { signal: AbortSignal.timeout(50000) });
  const j = await r.json();
  if (!r.ok) throw new Error(`${r.status} ${j.error}`);
  return { ...j, ms: Date.now() - from };
};
const clock = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(11, 19);
const near = (l) => l.filter((a) => a.arrtime <= 420 && !a.notime);
const ROUNDS = Number(process.env.ROUNDS ?? 2); // 앱처럼 30초마다 새로 받는다
const total = { near: 0, wrong: 0, firstGone: 0, firstNear: 0, order: 0, failed: 0 };
for (let round = 0; round < ROUNDS; round++) {
if (round) await new Promise((r) => setTimeout(r, 25_000));
for (const node of stops) {
  const city = node.startsWith('ASB') ? '34040' : '34010';
  const lines = [];
  try {
    const all = await get(`stop-routes?city=${city}&node=${node}`);
    const first = await get(`arrivals?city=${city}&node=${node}`);
    const then = first.stale ? await get(`arrivals?city=${city}&node=${node}&wait=1`) : first;
    const routes = [...new Set(near(then.items).map((a) => a.routeid))];
    lines.push(`\n${clock()} ${node} 노선 ${new Set(all.items.map((r) => r.routeid)).size}(겹침 ${all.items.length - new Set(all.items.map((r) => r.routeid)).size}) 처음 ${first.ms}ms 나이 ${first.age} stale ${first.stale} ${first.items.length}대 → 다시 ${then.ms}ms ${then.items.length}대, 7분 안 노선 ${routes.length}개, 시간 모름 ${then.items.filter((a) => a.notime).length}대`);
    const unknown = then.items.filter((a) => !all.items.some((r) => r.routeid === a.routeid));
    if (unknown.length) lines.push(`  노선 목록에 없는 버스: ${unknown.map((a) => a.routeno)}`);
    // 처음 답에서 곧 온다고 했다가 사라진 버스
    const nearFirst = [...new Set(near(first.items).filter((a) => a.arrtime <= 120).map((a) => a.routeid))];
    const gone = nearFirst.filter((id) => !near(then.items).some((a) => a.routeid === id));
    total.firstNear += nearFirst.length; total.firstGone += gone.length;
    if (gone.length) lines.push(`  처음에만 곧 온다고 한 노선: ${gone.map((id) => first.items.find((a) => a.routeid === id).routeno)}`);
    // 답을 받고 위치를 묻기까지의 틈이 길면 그사이 버스가 움직인다. 네 개씩 함께 묻는다.
    const found = [];
    for (let i = 0; i < routes.length; i += 4) {
      found.push(...await Promise.all(routes.slice(i, i + 4).map((id) => Promise.all([get(`buses?city=${city}&route=${id}&wait=1`), get(`route-stops?city=${city}&route=${id}`)]).catch((e) => e))));
    }
    for (const [i, id] of routes.entries()) {
      if (found[i] instanceof Error) { lines.push(`  ? ${i + 1}번째 ${id} 위치를 못 받음: ${found[i].message}`); total.failed++; continue; }
      const [buses, rs] = found[i];
      const here = rs.items.filter((s) => s.nodeid === node).map((s) => s.nodeord);
      const mine = then.items.filter((a) => a.routeid === id).sort((a, b) => a.arrprevstationcnt - b.arrprevstationcnt);
      const real = buses.items.map((b) => Math.min(...here.map((o) => o - b.nodeord).filter((n) => n > 0))).filter(Number.isFinite).sort((a, b) => a - b);
      const gap = real.length ? mine[0].arrprevstationcnt - real[0] : null;
      const bad = gap === null || Math.abs(gap) > 1;
      total.near++; if (bad) total.wrong++;
      const twisted = mine.some((a, i) => i && a.arrtime < mine[i - 1].arrtime);
      if (twisted) total.order++;
      lines.push(`  ${bad ? 'X' : 'o'} ${routes.indexOf(id) + 1}번째 ${mine[0].routeno} ${id} 정류장 [${mine.map((a) => `${a.arrtime}초/${a.arrprevstationcnt}전${a.notime ? '?' : ''}`).join(' ')}] 버스 [${real}] 순번 ${here}/${Math.max(...rs.items.map((x) => x.nodeord))} 전체 ${buses.items.map((b) => `${String(b.vehicleno).slice(-4)}@${b.nodeord}`).join(' ')}${twisted ? ' 먼 버스가 더 빨리 온다고 함' : ''}`);
    }
    // 정류장 수에 비해 너무 오래 걸린다는 버스. 어디에 있는 버스인지 함께 본다.
    for (const a of then.items.filter((a) => !a.notime && a.arrtime > 600 && a.arrtime > 240 * a.arrprevstationcnt)) {
      const [b, rs] = await Promise.all([get(`buses?city=${city}&route=${a.routeid}&wait=1`), get(`route-stops?city=${city}&route=${a.routeid}`)]);
      const ords = rs.items.map((x) => x.nodeord);
      lines.push(`  느린 버스: ${a.routeno} ${a.routeid} ${a.arrtime}초/${a.arrprevstationcnt}전, 처음 답 ${first.items.filter((x) => x.routeid === a.routeid).map((x) => `${x.arrtime}초/${x.arrprevstationcnt}전`)}, 순번 ${rs.items.filter((x) => x.nodeid === node).map((x) => x.nodeord)} (${Math.min(...ords)}~${Math.max(...ords)}), 버스 ${b.items.map((x) => `${String(x.vehicleno).slice(-4)}@${x.nodeord}`).join(' ')}`);
    }
    const mixed = Object.values(Object.groupBy(then.items, (a) => a.routeid)).filter((l) => l.length > 1 && [...l].sort((a, b) => a.arrprevstationcnt - b.arrprevstationcnt).some((a, i, s) => i && !a.notime && !s[i - 1].notime && a.arrtime < s[i - 1].arrtime));
    if (mixed.length) lines.push(`  시간 순서가 뒤바뀐 노선: ${mixed.map((l) => `${l[0].routeno} ${l.map((a) => `${a.arrtime}초/${a.arrprevstationcnt}전`).join(' ')}`).join(' | ')}`);
    lines.push(`  먼 버스: ${then.items.filter((a) => !routes.includes(a.routeid)).map((a) => `${a.routeno} ${a.arrtime}초/${a.arrprevstationcnt}전${a.notime ? '?' : ''}`).join(', ')}`);
  } catch (e) { lines.push(`${node} 실패 ${e.message}`); }
  console.log(lines.join('\n'));
}
}
console.log(`\n${clock()} 7분 안 노선 ${total.near}개 중 다름 ${total.wrong}, 못 잼 ${total.failed}. 처음 답의 2분 안 노선 ${total.firstNear}개 중 다시 받자 사라짐 ${total.firstGone}`);
