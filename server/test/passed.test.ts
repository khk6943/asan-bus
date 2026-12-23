import assert from 'node:assert/strict';
import { test } from 'node:test';
import { dropPassed, nearRoutes } from '../src/passed.ts';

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
