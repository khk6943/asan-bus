import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import { RouteIndex } from '../src/route-index.ts';
import { WarmStops, type Sql } from '../src/warm.ts';

const memory = (): Sql => {
  const db = new DatabaseSync(':memory:');
  return { exec: (q, ...args) => { const rows = db.prepare(q).all(...args) as Record<string, unknown>[]; return { toArray: () => rows }; } };
};
const at = (day: number, hour: number, min = 0) => Date.UTC(2026, 11, day, hour - 9, min);

test('미리 받기: 방금 연 정류장은 20분 동안', () => {
  const w = new WarmStops(memory());
  assert.equal(w.note('34040:A', at(24, 10)), true);
  assert.equal(w.note('34040:A', at(24, 10) + 5000), false); // 보는 동안 계속 적지 않는다
  assert.deepEqual(w.targets(at(24, 10, 19)), ['34040:A']);
  assert.deepEqual(w.targets(at(24, 10, 21)), []);
});

test('미리 받기: 비슷한 시각에 이틀 넘게 연 정류장만 그 시각 앞뒤로', () => {
  const w = new WarmStops(memory());
  w.note('34040:집', at(22, 8, 10));
  w.note('34040:집', at(23, 8, 40));
  w.note('34040:한번', at(23, 8, 40));
  assert.deepEqual(w.targets(at(24, 7)), ['34040:집']);
  assert.deepEqual(w.targets(at(24, 9, 59)), ['34040:집']);
  assert.deepEqual(w.targets(at(24, 12)), []);
  assert.deepEqual(w.targets(at(30, 8)), []); // 일주일이 지난 날은 세지 않는다
  w.forgetOld(at(31, 9));
  assert.deepEqual(w.targets(at(23, 8, 50)), []);
});

test('정류장에 서는 노선: 모든 노선을 모은 뒤에만 답한다', () => {
  const x = new RouteIndex(memory());
  const routes = [{ routeid: 'R1', routeno: 1 }, { routeid: 'R2', routeno: 2 }];
  x.put('34040', 'R1', [{ nodeid: 'N1' }, { nodeid: 'N10' }], at(24, 1));
  assert.equal(x.routesAt('34040', 'N10', routes), null);
  assert.deepEqual(x.missing('34040', routes, at(24, 2)), ['R2']);
  x.put('34040', 'R2', [{ nodeid: 'N10' }], at(24, 1));
  assert.deepEqual(x.routesAt('34040', 'N1', routes), [routes[0]]);
  assert.deepEqual(x.routesAt('34040', 'N10', routes), routes);
  assert.equal(x.routesAt('34040', 'N2', routes), null); // 없는 정류장은 TAGO에 묻는다
  assert.deepEqual(x.missing('34040', routes, at(31, 2)), ['R1', 'R2']);
});

test('정류장에 서는 노선: 빈 목록은 6시간 뒤에 다시 받는다', () => {
  const x = new RouteIndex(memory());
  const routes = [{ routeid: 'R1' }];
  x.put('34040', 'R1', [], at(24, 1));
  assert.deepEqual(x.missing('34040', routes, at(24, 6)), []);
  assert.deepEqual(x.missing('34040', routes, at(24, 8)), ['R1']);
});
