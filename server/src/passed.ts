import type { Item } from './tago.ts';

/**
 * TAGO의 도착 정보는 4분쯤마다 한꺼번에 바뀌고 그 사이에는 같은 답이 온다. 그래서 이미 지나간 버스가 "곧 도착"으로
 * 남는다. 버스 위치는 훨씬 자주 바뀌므로, 곧 온다는 버스는 위치와 견줘서 지나간 것을 빼고 남은 정류장 수를 맞춘다.
 * (server/check-passed.mjs로 2026-12-23에 잼)
 */

/** 이 시간(초) 안에 온다는 버스만 견준다. 더 먼 버스는 4분 사이에 지나갈 수 없다. */
const NEAR_SEC = 420;
const NEAR_STOPS = 5;
/** 한 번에 위치를 물어볼 노선 수 (가까운 순) */
const MAX_ROUTES = 12;
/** 위치가 도착 정보보다 늦을 수 있어서, 이만큼 더 멀리 보이는 버스도 온다던 그 버스로 본다 */
const LAG_STOPS = 2;
/** 도착 정보가 멈춰 있는 동안 버스가 이 정류장을 지나 더 갈 수 있는 정류장 수 */
const PASSED_STOPS = 12;

const num = (v: unknown) => Number(v);

/** 위치를 물어볼 노선들 (가까운 순) */
export function nearRoutes(arrivals: Item[]): string[] {
  // 시간을 믿을 수 없는 버스는 정류장 수로 본다. 기점에서 막 떠났을 수 있다.
  const isNear = (a: Item) => num(a.arrtime) <= NEAR_SEC || (a.notime !== undefined && num(a.arrprevstationcnt) <= NEAR_STOPS);
  const near = arrivals.filter(isNear).sort((a, b) => num(a.arrtime) - num(b.arrtime));
  return [...new Set(near.map((a) => String(a.routeid)))].slice(0, MAX_ROUTES);
}

/** 이보다 오래된 답과는 견주지 않는다 (초) */
const MAX_FROZEN_SEC = 300;
/** 아직 안 왔다고 아는 버스는 남은 시간이 다 지나도 이만큼은 남긴다. 앱은 다음 답을 받을 때까지 여기서 더 줄인다. */
const MIN_SEC = 30;

/**
 * 직전 답과 똑같은 버스에는 처음 그 답을 본 때(since)를 이어 적는다.
 * TAGO가 같은 답을 되풀이하는 동안에도 시간은 흐르므로, 답할 때 그만큼 뺀다.
 */
export function markSince(items: Item[], before: { at: number; items: Item[] } | undefined, now: number): Item[] {
  const key = (a: Item) => `${a.routeid}/${a.arrtime}/${a.arrprevstationcnt}`;
  const seen = new Map<string, number>();
  if (before && now - before.at <= MAX_FROZEN_SEC * 1000) {
    for (const a of before.items) seen.set(key(a), num(a.since ?? before.at));
  }
  return items.map((a) => ({ ...a, since: seen.get(key(a)) ?? now }));
}

/** 이보다 빨리(정류장마다 초) 온다는 기점 버스의 시간은 믿지 않는다. 달리는 버스는 정류장마다 40~100초 걸린다. */
const ORIGIN_MIN_PACE = 40;
/** 다 왔어야 할 때에서 이만큼(초) 지났는데 위치에도 없으면 지나간 것으로 본다. 종점 가까이에서는 지나간 버스가 위치에서 바로 사라진다. */
const OVERDUE_SEC = 60;

const tooFast = (a: Item) => num(a.arrtime) < num(a.arrprevstationcnt) * ORIGIN_MIN_PACE;
/** 이보다 늦게 온다는 기점 버스의 시간도 믿지 않는다: 정류장마다 ORIGIN_MAX_PACE초에 여유 ORIGIN_SPARE초 */
const ORIGIN_MAX_PACE = 120;
const ORIGIN_SPARE = 180;
const tooSlow = (a: Item) => num(a.arrtime) > num(a.arrprevstationcnt) * ORIGIN_MAX_PACE + ORIGIN_SPARE;

/** 기점에 있는 버스라면 믿을 수 없는 시간 */
const oddTime = (a: Item) => tooFast(a) || tooSlow(a);
/** 같은 노선에서 더 앞에 있는 버스보다 먼저 온다는 버스 (2026-12-25 13번: 15정류장 앞은 1652초, 기점인 25정류장 앞은 1010초) */
const overtakes = (a: Item, all: Item[]) =>
  all.some((b) => b.routeid === a.routeid && num(b.arrprevstationcnt) < num(a.arrprevstationcnt) && num(b.arrtime) > num(a.arrtime));

/** 기점에 있는지 확인해야 할 만큼 시간이 이상한 노선들 */
export const oddRoutes = (items: Item[]) => new Set(items.filter((a) => oddTime(a) || overtakes(a, items)).map((a) => String(a.routeid)));

/**
 * 기점에 있는 버스에는 TAGO가 거리와 상관없이 820초쯤을 준다. 25정류장 앞에서도 13분이라고 했다가 떠나면 30분으로 바뀐다
 * (2026-12-24 430번, 500번). 1820초를 주기도 한다. 아고오거리에서 430번이 3정류장 앞인데 30분이라고 했지만 2분 뒤 같은 노선 버스가 1정류장 앞에 있었다. 그런 시간에는 notime을 달아서 앱이 몇 분이라고 말하지 않게 한다.
 */
export function markNoTime(arrivals: Item[], stops: Item[], node: string): Item[] {
  if (stops.length === 0) return arrivals;
  const origin = Math.min(...stops.map((s) => num(s.nodeord)));
  const here = stops.filter((s) => s.nodeid === node).map((s) => num(s.nodeord));
  return arrivals.map((a) => {
    const away = num(a.arrprevstationcnt);
    const wrong = away > 0 && here.some((o) => o - away === origin) && (oddTime(a) || overtakes(a, arrivals));
    return wrong ? { ...a, notime: 1 } : a;
  });
}

const goneSec = (a: Item, at: number) => (a.since === undefined ? 0 : Math.max(0, Math.round((at - num(a.since)) / 1000)));

/** 위치를 모르는 버스의 남은 시간. at은 TAGO에서 이 답을 받은 때 */
export function withoutSince(item: Item, at: number): Item {
  const { since, ...a } = item;
  const said = num(a.arrtime);
  const gone = goneSec(item, at);
  if (gone === 0 || !(said > 0)) return a;
  return { ...a, arrtime: Math.max(said - gone, Math.min(said, MIN_SEC)) };
}

/** 위치 목록에서 사라진 버스. seenAt은 마지막으로 보인 때, missed는 그 뒤로 안 보인 답의 수 */
export type Vanished = { vehicleno: string; nodeord: number; seenAt: number; missed: number };
/** 한 번 안 보이는 것은 신호가 잠깐 끊긴 것일 수 있어서, 이만큼 이어서 안 보여야 믿는다 */
const MISSED_TWICE = 2;

/** 새 위치 답을 직전 답과 견주어, 보이다가 사라진 버스를 적어 둔다. 다시 보이면 지운다. */
export function trackVanished(old: Vanished[], before: { at: number; items: Item[] } | undefined, buses: Item[], now: number): Vanished[] {
  if (buses.length === 0) return old; // 빈 답은 TAGO가 잘못 준 것일 수 있다
  const seen = new Set(buses.map((b) => String(b.vehicleno)));
  const known = new Set(old.map((v) => v.vehicleno));
  const gone = (before?.items ?? [])
    .filter((b) => b.vehicleno && !known.has(String(b.vehicleno)))
    .map((b) => ({ vehicleno: String(b.vehicleno), nodeord: num(b.nodeord), seenAt: before!.at, missed: 0 }));
  return [...old, ...gone]
    .filter((v) => !seen.has(v.vehicleno) && now - v.seenAt <= MAX_FROZEN_SEC * 1000)
    .map((v) => ({ ...v, missed: v.missed + 1 }));
}

/**
 * 한 노선의 도착 정보를 버스 위치에 맞춘다.
 * live: 위치가 1분 안의 것이면 true. 도착 정보에 아직 없는 버스도 위치에 보이면 넣는다.
 * 위치에서 이 정류장에 왔거나 지나간 버스가 보일 때만 뺀다. 위치를 보내지 않는 버스는 그대로 둔다.
 * vanished: 종점에 닿은 버스는 위치에서 사라진다. 종점 바로 앞까지 온 것을 본 버스만 운행을 마친 것으로 보고 뺀다.
 */
export function dropPassed(arrivals: Item[], buses: Item[], stops: Item[], node: string, at = 0, live = false, vanished: Vanished[] = []): Item[] {
  const plain = (list: Item[]) => list.map((a) => withoutSince(a, at));
  // 한 노선이 같은 정류장에 두 번 서기도 한다
  const here = stops.filter((s) => s.nodeid === node).map((s) => num(s.nodeord));
  const byDistance = [...arrivals].sort((a, b) => num(a.arrprevstationcnt) - num(b.arrprevstationcnt));
  if (here.length === 0 || byDistance.length === 0) return plain(arrivals);

  const farthest = num(byDistance.at(-1)!.arrprevstationcnt);
  const origin = Math.min(...stops.map((s) => num(s.nodeord)));
  const coming: number[] = [];
  let unlisted = true; // 기점에 서 있는 버스가 섞이면 떠날지 알 수 없다
  let passed = 0;
  for (const b of buses) {
    const left = here.map((o) => o - num(b.nodeord));
    const ahead = left.filter((n) => n > 0);
    const next = ahead.length ? Math.min(...ahead) : Infinity;
    if (next <= farthest + LAG_STOPS) {
      coming.push(next);
      if (num(b.nodeord) <= origin) unlisted = false;
    }
    else if (left.some((n) => n <= 0 && n >= -PASSED_STOPS)) passed++;
  }
  coming.sort((a, b) => a - b);

  // 버스는 앞으로만 가므로, 모자라는 만큼 가장 가깝다던 버스부터 지나간 것이다. 멀리 있다던 버스는 벌써 지나갔을 수 없다.
  const near = byDistance.filter((a) => num(a.arrtime) <= NEAR_SEC).length;
  let kept = byDistance.slice(Math.min(passed, near, Math.max(0, byDistance.length - coming.length)));
  let unseen = kept.length - coming.length;
  const last = Math.max(...stops.map((s) => num(s.nodeord)));
  // 이 정류장이 종점이거나 바로 앞일 때만. 더 앞 정류장에서는 지나간 버스가 위치에 보인다.
  const ending = here.some((o) => last - o <= 1);
  const finished = ending ? vanished.filter((v) => v.missed >= MISSED_TWICE && v.nodeord >= last - 1) : [];
  kept = kept.filter((a) => {
    if (unseen <= 0 || num(a.arrtime) > NEAR_SEC || num(a.arrprevstationcnt) > LAG_STOPS) return true;
    // 그 버스가 보이는 동안에도 적혀 있던 도착 정보여야 그 버스의 것이다. 그 뒤에 새로 적힌 것은 다른 버스일 수 있다.
    const i = finished.findIndex((v) => num(a.since ?? at) <= v.seenAt);
    if (i < 0) return true;
    finished.splice(i, 1);
    unseen--;
    return false;
  });
  kept = kept.filter((a) => !(unseen > 0 && num(a.arrtime) <= NEAR_SEC && goneSec(a, at) > num(a.arrtime) + OVERDUE_SEC && unseen--));
  // 종점에서 위치에 안 보이는 버스는 이미 닿았는지, 신호 없이 오는 중인지 알 수 없다. 숨기지 않되 "곧 도착"이라고도 하지 않는다.
  const unsure: Item[] = [];
  while (live && ending && unseen > 0 && num(kept[0].arrtime) <= NEAR_SEC) {
    unsure.push({ ...withoutSince(kept.shift()!, at), notime: 1 });
    unseen--;
  }
  if (live && unlisted && kept.length > 0 && coming.length > kept.length && coming[0] > 1) {
    // 빠진 버스는 가장 가까운 거리로 적힌 버스가 정류장마다 걸리는 시간으로 센다. 어떤 차인지는 모른다.
    kept = coming.map((n) => {
      const like = kept.reduce((x, y) => (Math.abs(num(y.arrprevstationcnt) - n) < Math.abs(num(x.arrprevstationcnt) - n) ? y : x));
      if (num(like.arrprevstationcnt) === n) return like;
      const { vehicletp, ...rest } = like;
      return { ...rest, arrprevstationcnt: n, arrtime: Math.round((num(like.arrtime) * n) / Math.max(1, num(like.arrprevstationcnt))), since: at };
    });
  }
  // 도착 정보에 없는 버스가 더 있으면, 적힌 버스마다 적힌 거리보다 멀지 않은 가운데 가장 먼 버스로 본다
  const matched: number[] = [];
  for (let i = kept.length - 1, j = coming.length - 1; i >= 0; i--, j--) {
    while (j >= 0 && coming[j] > num(kept[i].arrprevstationcnt) + LAG_STOPS) j--;
    if (j < 0) break;
    matched.unshift(coming[j]);
  }
  if (kept.length > coming.length || matched.length !== kept.length) return [...unsure, ...plain(kept)];
  return [...unsure, ...kept.map((a, i) => {
    const said = num(a.arrprevstationcnt);
    const time = num(a.arrtime);
    // 지난 시간만큼 줄이되, 지금 있는 정류장과 그다음 정류장 사이에서 걸릴 시간을 벗어나지 않게 한다.
    // 그래야 기점에 서 있는 버스가 시간만 흘러 "곧 도착"이 되지 않는다.
    const from = (left: number) => (said > 0 ? Math.min(time, (time * left) / said) : time);
    const arrtime = Math.max(MIN_SEC, from(matched[i] - 1), Math.min(from(matched[i]), num(withoutSince(a, at).arrtime)));
    const { since, ...rest } = a;
    return { ...rest, arrprevstationcnt: Math.min(said, matched[i]), arrtime: Math.round(time > 0 ? Math.min(time, arrtime) : arrtime) };
  })];
}

/**
 * 도착 정보에 아예 없는 노선에서, 위치로 보아 이 정류장으로 오고 있는 버스 (2026-12-24 온양터미널 621번).
 * 언제 올지는 모르므로 notime을 단다. arrtime은 notime을 모르는 옛날 앱이 "곧 도착"이라고 하지 않게 하는 어림값이다.
 */
export function unlistedBuses(route: Item, buses: Item[], stops: Item[], node: string, minAway: number): Item[] {
  const here = stops.filter((s) => s.nodeid === node).map((s) => num(s.nodeord));
  const origin = Math.min(...stops.map((s) => num(s.nodeord)));
  return buses
    .filter((b) => num(b.nodeord) > origin) // 기점에 서 있는 버스는 "출발 대기"로 보여준다
    .map((b) => Math.min(...here.map((o) => o - num(b.nodeord)).filter((n) => n > 0)))
    .filter((n) => n >= minAway && n < Infinity)
    .sort((a, b) => a - b)
    .slice(0, 2)
    .map((n) => ({ routeid: route.routeid, routeno: route.routeno, routetp: route.routetp, arrtime: n * 80, arrprevstationcnt: n, notime: 1 }));
}
