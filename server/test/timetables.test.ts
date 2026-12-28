import assert from 'node:assert/strict';
import { test } from 'node:test';
import { CHANGES, HOLIDAYS, TIMETABLES, koreaDate, mayBeRunning, timetablesOn } from '../src/timetables.ts';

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

test('방학에 쉬는 학생 노선은 그 기간에만 시각을 비운다', () => {
  const on = (id: string, day: string) => timetablesOn('34010', day).find((t) => t.routeid === `CAB${id}`)!;
  assert.deepEqual(on('285000046', '2026-12-24').times, ['06:20', '06:40']); // 92
  assert.deepEqual(on('285000046', '2026-12-28').times, []);
  assert.equal(on('285000046', '2026-12-28').note, '방학이라 1월 31일까지 쉬어요.');
  assert.equal(on('285000046', '2027-01-31').times.length, 2); // 일요일: 앱에 내일 첫차가 나온다
  assert.equal(on('285000046', '2027-02-05').times.length, 2);
  assert.equal(on('285000046', '2027-02-08').times.length, 0);
  assert.equal(on('285000047', '2027-02-01').times.length, 0); // 93은 월요일까지 쉰다
  assert.equal(on('285000052', '2027-01-08').times.length, 1); // 97
  assert.equal(on('285000052', '2027-01-11').times.length, 0);
  // 3월 2일에는 모두 원래대로
  assert.ok(timetablesOn('34010', '2027-03-02').every((t) => t.times.length > 0 && !t.off));
  // 1월 중순에 쉬는 것은 학생 노선 13개 방향뿐이다
  assert.equal(timetablesOn('34010', '2027-01-15').filter((t) => t.times.length === 0).length, 13);
  assert.deepEqual(timetablesOn('34040', '2027-01-15'), TIMETABLES['34040']);
});

test('한국 날짜', () => {
  assert.equal(koreaDate(Date.UTC(2026, 11, 24, 14, 59)), '2026-12-24');
  assert.equal(koreaDate(Date.UTC(2026, 11, 24, 15, 0)), '2026-12-25');
});

test('다가오는 방학은 시각을 둔 채 쉬는 날만 알려준다', () => {
  const on = (day: string) => timetablesOn('34010', day).find((t) => t.routeid === 'CAB285000053')!; // 99
  assert.ok(on('2027-01-05').times.length > 0);
  assert.deepEqual(on('2027-01-05').off, [['2027-01-06', '2027-03-01']]);
  assert.equal(on('2027-01-06').off, undefined);
  assert.equal(on('2027-03-02').off, undefined);
});

test('날짜가 정해진 변경은 그날부터 쓰고, 그 전에는 안내만 한다', () => {
  const on = (id: string, day: string) => timetablesOn('34010', day).find((t) => t.routeid === `CAB${id}`)!;
  assert.deepEqual(on('285000189', '2026-12-31').times, ['06:00', '09:40', '13:20', '17:00', '19:40']); // 530
  assert.match(on('285000189', '2026-12-31').note!, /^1월 1일부터 시간표가 바뀌어요\./);
  assert.deepEqual(on('285000189', '2027-01-01').times, ['06:00', '09:00', '12:00', '15:00', '18:00', '19:40']);
  assert.doesNotMatch(on('285000189', '2027-01-01').note!, /바뀌어요/);
  // 공지에 적힌 대로 한 번만 바뀐 노선
  const moved = (id: string) => {
    const [a, b] = [on(id, '2026-12-31').times, on(id, '2027-01-01').times];
    return [a.filter((x) => !b.includes(x)), b.filter((x) => !a.includes(x))];
  };
  assert.deepEqual(moved('285000403'), [['07:30'], ['07:15']]); // 85
  assert.deepEqual(moved('285000296'), [['18:20'], ['18:40']]); // 147
  assert.deepEqual(moved('285000326'), [['17:10'], ['17:15']]); // 800
  // 공지 사진의 칸 수: 6번 44, 14번 67·66
  assert.deepEqual(['285000412', '285000012', '285000013'].map((id) => on(id, '2027-01-01').times.length), [44, 67, 66]);
  // 바뀌는 노선 말고는 그대로다
  const ids = CHANGES.flatMap((c) => c.items).map((t) => t.routeid);
  const rest = (day: string) => timetablesOn('34010', day).filter((t) => !ids.includes(t.routeid) && t.times.length > 0 && !t.off);
  assert.deepEqual(rest('2027-03-02'), TIMETABLES['34010'].filter((t) => !ids.includes(t.routeid)));
  for (const { items } of CHANGES) for (const t of items) assert.deepEqual(t.times, [...new Set(t.times)].sort());
});
