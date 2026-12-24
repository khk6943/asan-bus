import assert from 'node:assert/strict';
import { test } from 'node:test';
import { HOLIDAYS, TIMETABLES, mayBeRunning } from '../src/timetables.ts';

const asan = (id: string) => TIMETABLES['34040'].find((t) => t.routeid === `ASB${id}`)!;

test('시간표: 시각 형식이 맞고 이른 순이며, 노선이 겹치지 않는다', () => {
  for (const list of Object.values(TIMETABLES)) {
    assert.equal(new Set(list.map((t) => t.routeid)).size, list.length);
    for (const t of list) {
      assert.match(t.routeid, /^(ASB|CAB)\d{9}$/);
      assert.match(t.checked, /^\d{4}-\d\d-\d\d$/);
      assert.ok(t.start && t.times.length > 0);
      for (const x of t.times) assert.match(x, /^([01]\d|2[0-3]):[0-5]\d$/);
      assert.deepEqual(t.times, [...new Set(t.times)].sort(), t.routeid);
    }
  }
});

test('요즘 떠난 버스가 있을 만한 노선만 고른다', () => {
  const at = (h: number, m = 0) => h * 60 + m;
  assert.equal(mayBeRunning('ASB288000331', at(8, 30)), true); // 3번은 07:50 한 번
  assert.equal(mayBeRunning('ASB288000331', at(12)), false);
  assert.equal(mayBeRunning('ASB288000331', at(7, 40)), false);
  assert.equal(mayBeRunning('ASB288001033', at(0, 30)), true); // 심야1 23:35
  assert.equal(mayBeRunning('ASB999999999', at(12)), true); // 시간표가 없다
});

test('평일만, 방학에도 쉬는 시각 표시', () => {
  assert.deepEqual(asan('288000223').school, ['07:35']);
  assert.deepEqual(asan('288000223').weekday, ['07:35']);
  assert.deepEqual(asan('288000014').weekday, ['07:30']);
  assert.equal(asan('288000014').school, undefined);
  assert.equal(asan('288001033').weekday, undefined);
});

test('천안 학생 노선은 평일에만 다니고 방학에 쉰다', () => {
  const t = TIMETABLES['34010'].find((x) => x.routeid === 'CAB285000050')!;
  assert.deepEqual(t.weekday, ['07:25', '07:30', '07:35']);
  assert.deepEqual(t.school, t.weekday);
});

test('두 도시 시간표에 같은 노선이 겹치지 않는다', () => {
  const ids = Object.values(TIMETABLES).flat().map((t) => t.routeid.slice(3));
  assert.equal(new Set(ids).size, ids.length);
});

test('공휴일은 날짜순이고 겹치지 않는다', () => {
  assert.deepEqual(HOLIDAYS, [...new Set(HOLIDAYS)].sort());
});
