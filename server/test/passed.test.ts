import assert from 'node:assert/strict';
import { test } from 'node:test';
import { dropPassed, markNoTime, markSince, nearRoutes, oddRoutes, trackVanished, unlistedBuses, withoutSince } from '../src/passed.ts';

const stops = Array.from({ length: 40 }, (_, i) => ({ nodeid: `S${i + 1}`, nodeord: i + 1 }));
const bus = (nodeord: number) => ({ nodeord });
const arr = (arrtime: number, arrprevstationcnt: number) => ({ routeid: 'R', arrtime, arrprevstationcnt });

test('이미 지나간 버스는 뺀다 (2026-12-23 450번 실제 답: 7번째 정류장, 버스는 10번째)', () => {
  assert.deepEqual(dropPassed([arr(36, 1)], [bus(10), bus(53)], stops, 'S7'), []);
});

test('지금 이 정류장에 와 있는 버스도 뺀다 (두정역 14번)', () => {
  assert.deepEqual(dropPassed([arr(180, 2)], [bus(20)], stops, 'S20'), []);
});

test('앞 버스만 지나갔으면 다음 버스는 남긴다', () => {
  assert.deepEqual(dropPassed([arr(1200, 12), arr(60, 1)], [bus(21), bus(10)], stops, 'S20'), [arr(1000, 10)]);
});

test('더 가까워진 버스는 남은 정류장과 시간을 맞춘다', () => {
  assert.deepEqual(dropPassed([arr(400, 4)], [bus(18)], stops, 'S20'), [arr(200, 2)]);
});

test('위치가 도착 정보와 맞거나 더 늦으면 그대로 둔다', () => {
  assert.deepEqual(dropPassed([arr(200, 2)], [bus(18)], stops, 'S20'), [arr(200, 2)]);
});

test('위치가 한발 늦어도 아직 안 온 버스를 앞서 지나간 버스로 잘못 알고 빼지 않는다 (2026-12-23 22:15 87번)', () => {
  assert.deepEqual(dropPassed([arr(58, 1)], [bus(10), bus(20)], stops, 'S12'), [arr(58, 1)]);
});

test('멀리 있다던 버스는 위치가 안 보여도 지나갔다고 하지 않는다', () => {
  assert.deepEqual(dropPassed([arr(1600, 15)], [bus(25)], stops, 'S20'), [arr(1600, 15)]);
});

test('공공데이터가 같은 답을 되풀이하면 그동안 지난 시간을 뺀다', () => {
  const first = markSince([arr(800, 9)], undefined, 1000_000);
  const same = markSince([arr(800, 9)], { at: 1000_000, items: first }, 1030_000);
  const again = markSince([arr(800, 9)], { at: 1030_000, items: same }, 1090_000);
  assert.deepEqual(withoutSince(again[0], 1090_000), arr(710, 9));
  // 바뀐 답은 새로 센다
  assert.deepEqual(withoutSince(markSince([arr(640, 7)], { at: 1090_000, items: again }, 1120_000)[0], 1120_000), arr(640, 7));
  // 오래전 답과 우연히 같은 것은 새 답이다
  assert.deepEqual(withoutSince(markSince([arr(800, 9)], { at: 1000_000, items: first }, 1400_000)[0], 1400_000), arr(800, 9));
  // 위치를 모르는 버스는 시간이 다 지나도 남긴다
  assert.deepEqual(withoutSince({ ...arr(60, 1), since: 0 }, 200_000), arr(30, 1));
});

test('시간이 흘러도 버스가 있는 자리보다 앞서 줄이지 않는다', () => {
  const old = { ...arr(400, 4), since: 0 };
  assert.deepEqual(dropPassed([old], [bus(16)], stops, 'S20', 50_000), [arr(350, 4)]);
  // 기점에 서 있는 버스는 시간만 흘러 "곧 도착"이 되지 않는다
  assert.deepEqual(dropPassed([old], [bus(16)], stops, 'S20', 240_000), [arr(300, 4)]);
  assert.deepEqual(dropPassed([old], [bus(18)], stops, 'S20', 50_000), [arr(200, 2)]);
});

test('기점에 있는 버스가 말이 안 되게 빨리 온다고 하면 시간을 믿지 않는다 (2026-12-24 430번)', () => {
  assert.deepEqual(markNoTime([arr(787, 25)], stops, 'S26'), [{ ...arr(787, 25), notime: 1 }]);
  assert.deepEqual(markNoTime([arr(2230, 35)], stops, 'S36'), [arr(2230, 35)]); // 200번: 맞는 시간
  assert.deepEqual(markNoTime([arr(820, 25)], stops, 'S30'), [arr(820, 25)]); // 기점이 아니다
  assert.deepEqual(markNoTime([arr(820, 25)], [], 'S26'), [arr(820, 25)]);
});

test('올 때가 한참 지났는데 위치에 없는 버스는 뺀다 (2026-12-24 991번, 종점 앞)', () => {
  const late = { ...arr(27, 1), since: 0 };
  const next = { ...arr(1998, 27), since: 80_000 };
  assert.equal(dropPassed([late, next], [bus(13)], stops, 'S39', 60_000).length, 2);
  assert.deepEqual(dropPassed([late, next], [bus(13)], stops, 'S39', 100_000), [arr(1924, 26)]);
  // 위치에 보이면 늦어도 남긴다
  assert.equal(dropPassed([late], [bus(38)], stops, 'S39', 100_000).length, 1);
});

test('도착 정보에 아직 없는 버스도 1분 안의 위치에 보이면 넣는다 (2026-12-24 종합터미널 13번)', () => {
  const list = [arr(600, 6)];
  assert.deepEqual(dropPassed(list, [bus(18), bus(14)], stops, 'S20', 0, true), [arr(200, 2), arr(600, 6)]);
  assert.deepEqual(dropPassed(list, [bus(18), bus(14)], stops, 'S20', 0, false), list); // 오래된 위치
  assert.deepEqual(dropPassed(list, [bus(19), bus(14)], stops, 'S20', 0, true), list); // 벌써 왔을 수 있다
  assert.deepEqual(dropPassed(list, [bus(1), bus(3)], stops, 'S7', 0, true), list); // 기점에 서 있다
});

test('도착 정보에 아예 없는 노선은 오고 있는 버스를 위치로 찾는다 (2026-12-24 온양터미널 621번)', () => {
  const route = { routeid: 'R', routeno: 621, routetp: '간선버스', startnodenm: 'x' };
  const found = (buses: { nodeord: number }[], min = 2) => unlistedBuses(route, buses, stops, 'S20', min).map((a) => [a.arrprevstationcnt, a.notime]);
  assert.deepEqual(found([bus(8), bus(25)]), [[12, 1]]);
  assert.deepEqual(found([bus(1)]), []); // 기점에 서 있다
  assert.deepEqual(found([bus(19), bus(20)]), []); // 벌써 왔을 수 있다
  assert.deepEqual(found([bus(16)], 5), []); // 오래된 위치
  assert.deepEqual(unlistedBuses(route, [bus(8)], [], 'S20', 2), []);
});

test('종점 바로 앞까지 온 것을 본 버스가 사라졌을 때만 운행을 마친 것으로 본다 (2026-12-24 종합터미널 121번)', () => {
  const car = (vehicleno: string, nodeord: number) => ({ vehicleno, nodeord });
  const first = { at: 1000, items: [car('A', 39), car('B', 21)] };
  const once = trackVanished([], first, [car('B', 21)], 30_000);
  const gone = trackVanished(once, { at: 30_000, items: [car('B', 21)] }, [car('B', 21)], 60_000);
  assert.deepEqual(gone, [{ vehicleno: 'A', nodeord: 39, seenAt: 1000, missed: 2 }]);
  const a = { ...arr(84, 1), since: 500 };
  const b = { ...arr(1900, 19), since: 500 };
  const drop = (list: object[], v = gone, node = 'S40') => dropPassed(list as ReturnType<typeof arr>[], [car('B', 21)], stops, node, 30_000, true, v).length;
  assert.equal(drop([a, b]), 1);
  assert.equal(drop([a, b], []), 2); // 신호가 없어서 본 적 없는 버스는 남긴다
  assert.equal(drop([a, b], once), 2); // 한 번만 안 보였다
  assert.equal(drop([a, b], [{ ...gone[0], nodeord: 37 }]), 2); // 종점 바로 앞까지 온 것은 못 봤다
  assert.equal(drop([{ ...a, since: 2000 }, b]), 2); // 사라진 뒤에 새로 적힌 버스
  assert.equal(drop([a, { ...arr(150, 2), since: 500 }, b]), 2); // 사라진 버스 수만큼만 뺀다
  assert.deepEqual(trackVanished(gone, { at: 60_000, items: [car('B', 21)] }, [car('A', 40), car('B', 22)], 90_000), []); // 다시 보인다
  assert.equal(trackVanished([], first, [], 30_000).length, 0); // 빈 답은 믿지 않는다
});

test('종점에서 위치에 안 보이는 가까운 버스는 남기되 시간을 말하지 않는다 (2026-12-24 500번, 900번)', () => {
  const seen = [bus(22), bus(2)];
  // 다음 버스는 위치에 맞춘다
  assert.deepEqual(dropPassed([arr(79, 1), arr(1980, 22)], [bus(22)], stops, 'S40', 0, true), [{ ...arr(79, 1), notime: 1 }, arr(1620, 18)]);
  assert.deepEqual(dropPassed([arr(136, 1)], seen, stops, 'S40', 0, true), [{ ...arr(136, 1), notime: 1 }]);
  assert.deepEqual(dropPassed([arr(136, 1)], [bus(39)], stops, 'S40', 0, true), [arr(136, 1)]); // 오고 있는 것이 보인다
  assert.deepEqual(dropPassed([arr(136, 1)], seen, stops, 'S40'), [arr(136, 1)]); // 오래된 위치로는 바꾸지 않는다
  assert.deepEqual(dropPassed([arr(136, 1)], [bus(2)], stops, 'S20', 0, true), [arr(136, 1)]); // 종점이 아니다
  assert.deepEqual(dropPassed([arr(900, 9)], seen, stops, 'S40', 0, true), [arr(900, 9)]); // 멀다
});

test('기점 버스가 몇 정류장 앞인데 30분 걸린다는 시간도 믿지 않는다 (2026-12-24 17:22 430번 1820초)', () => {
  const [a] = markNoTime([arr(1820, 3)], stops, 'S4');
  assert.equal(a.notime, 1);
  assert.deepEqual(nearRoutes([a]), ['R']); // 막 떠났을 수 있어 위치를 먼저 묻는다
  assert.equal(dropPassed([a], [bus(3)], stops, 'S4', 0, true)[0].notime, 1); // 떠난 뒤에도 틀린 시간을 줄여 쓰지 않는다
  assert.deepEqual(markNoTime([arr(1820, 3)], stops, 'S20'), [arr(1820, 3)]); // 기점에 있지 않다
  assert.deepEqual(markNoTime([arr(300, 3)], stops, 'S4'), [arr(300, 3)]); // 그럴 만한 시간
});

test('앞 버스보다 먼저 온다는 기점 버스의 시간은 믿지 않고, 앞 버스는 위치에 맞춘다 (2026-12-25 13번)', () => {
  const list = markNoTime([arr(1010, 25), arr(1652, 15)], stops, 'S26');
  assert.deepEqual(oddRoutes([arr(1010, 25), arr(1652, 15)]), new Set(['R']));
  assert.deepEqual(oddRoutes([arr(2000, 25), arr(1000, 15)]), new Set());
  assert.deepEqual(list, [{ ...arr(1010, 25), notime: 1 }, arr(1652, 15)]);
  // 위치에는 11, 24, 25정류장 앞에 있다
  const fixed = dropPassed(list, [bus(15), bus(2), bus(1)], stops, 'S26', 0, true);
  assert.deepEqual(fixed.map((a) => [a.arrprevstationcnt, a.notime]), [[11, undefined], [25, 1]]);
  assert.equal(fixed[0].arrtime, Math.round((1652 * 11) / 15));
});

test('적힌 시간은 멀어도 위치로 보아 가까워진 노선은 가까운 노선으로 묻는다 (2026-12-24 6번: 574초/8전, 버스는 5전)', () => {
  const list = [{ ...arr(574, 8), since: 0 }];
  assert.deepEqual(nearRoutes(list), []);
  assert.deepEqual(nearRoutes(dropPassed(list, [bus(35)], stops, 'S40', 100_000)), ['R']);
  assert.deepEqual(nearRoutes([{ ...arr(426, 5), since: 0 }].map((a) => withoutSince(a, 104_000))), ['R']); // 11번
});

test('지나간 버스가 보이지 않으면 빼지 않는다', () => {
  assert.deepEqual(dropPassed([arr(100, 1)], [], stops, 'S20'), [arr(100, 1)]);
  assert.deepEqual(dropPassed([arr(100, 1)], [bus(38), bus(2)], stops, 'S20'), [arr(100, 1)]);
  assert.deepEqual(dropPassed([arr(100, 1)], [bus(21)], [], 'S20'), [arr(100, 1)]);
});

test('같은 정류장에 두 번 서는 노선은 다음에 설 차례로 센다', () => {
  const loop = [...stops, { nodeid: 'S5', nodeord: 41 }];
  assert.deepEqual(dropPassed([arr(300, 3)], [bus(38)], loop, 'S5'), [arr(300, 3)]);
});

test('곧 온다는 노선만 가까운 순으로 묻는다', () => {
  const a = [900, 200, 100, 100].map((arrtime, i) => ({ routeid: `R${i}`, arrtime }));
  assert.deepEqual(nearRoutes([...a, { routeid: 'R2', arrtime: 300 }]), ['R2', 'R3', 'R1']);
});
