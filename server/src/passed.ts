import type { Item } from './tago.ts';

/**
 * TAGO의 도착 정보는 4분쯤마다 한꺼번에 바뀌고 그 사이에는 같은 답이 온다. 그래서 이미 지나간 버스가 "곧 도착"으로
 * 남는다. 버스 위치는 훨씬 자주 바뀌므로, 곧 온다는 버스는 위치와 견줘서 지나간 것을 빼고 남은 정류장 수를 맞춘다.
 * (server/check-passed.mjs로 2026-12-23에 잼)
 */

/** 이 시간(초) 안에 온다는 버스만 견준다. 더 먼 버스는 4분 사이에 지나갈 수 없다. */
const NEAR_SEC = 420;
/** 한 번에 위치를 물어볼 노선 수 (가까운 순) */
const MAX_ROUTES = 6;
/** 도착 정보가 멈춰 있는 동안 버스가 이 정류장을 지나 더 갈 수 있는 정류장 수 */
const PASSED_STOPS = 12;

const num = (v: unknown) => Number(v);

/** 위치를 물어볼 노선들 */
export function nearRoutes(arrivals: Item[]): string[] {
  const near = arrivals.filter((a) => num(a.arrtime) <= NEAR_SEC).sort((a, b) => num(a.arrtime) - num(b.arrtime));
  return [...new Set(near.map((a) => String(a.routeid)))].slice(0, MAX_ROUTES);
}

/**
 * 한 노선의 도착 정보를 버스 위치에 맞춘다.
 * 위치에서 이 정류장에 왔거나 지나간 버스가 보일 때만 뺀다. 위치를 보내지 않는 버스는 그대로 둔다.
 */
export function dropPassed(arrivals: Item[], buses: Item[], stops: Item[], node: string): Item[] {
  // 한 노선이 같은 정류장에 두 번 서기도 한다
  const here = stops.filter((s) => s.nodeid === node).map((s) => num(s.nodeord));
  const byDistance = [...arrivals].sort((a, b) => num(a.arrprevstationcnt) - num(b.arrprevstationcnt));
  if (here.length === 0 || byDistance.length === 0) return arrivals;

  const farthest = num(byDistance.at(-1)!.arrprevstationcnt);
  const coming: number[] = [];
  let passed = 0;
  for (const b of buses) {
    const left = here.map((o) => o - num(b.nodeord));
    const ahead = left.filter((n) => n > 0);
    const next = ahead.length ? Math.min(...ahead) : Infinity;
    if (next <= farthest) coming.push(next);
    else if (left.some((n) => n <= 0 && n >= -PASSED_STOPS)) passed++;
  }
  coming.sort((a, b) => a - b);

  // 버스는 앞으로만 가므로, 모자라는 만큼 가장 가깝다던 버스부터 지나간 것이다
  const kept = byDistance.slice(Math.min(passed, Math.max(0, byDistance.length - coming.length)));
  if (kept.length !== coming.length) return kept;
  return kept.map((a, i) => {
    const said = num(a.arrprevstationcnt);
    if (coming[i] >= said) return a;
    return { ...a, arrprevstationcnt: coming[i], arrtime: Math.round((num(a.arrtime) * coming[i]) / said) };
  });
}
