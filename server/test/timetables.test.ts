import assert from 'node:assert/strict';
import { test } from 'node:test';
import { TIMETABLES } from '../src/timetables.ts';

test('시간표: 시각 형식이 맞고 이른 순이며, 노선이 겹치지 않는다', () => {
  for (const list of Object.values(TIMETABLES)) {
    assert.equal(new Set(list.map((t) => t.routeid)).size, list.length);
    for (const t of list) {
      assert.match(t.checked, /^\d{4}-\d\d-\d\d$/);
      assert.ok(t.times.length > 0);
      for (const x of t.times) assert.match(x, /^([01]\d|2[0-3]):[0-5]\d$/);
      assert.deepEqual(t.times, [...new Set(t.times)].sort(), t.routeid);
    }
  }
});
