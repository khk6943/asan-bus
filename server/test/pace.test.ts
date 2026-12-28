import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Pacer } from '../src/pace.ts';
import { fetchItems } from '../src/tago.ts';

test('요청 사이를 띄운다', async () => {
  const p = new Pacer(20);
  const from = Date.now();
  await Promise.all([p.turn(), p.turn(), p.turn(), p.turn()]);
  assert.ok(Date.now() - from >= 55);
});

test('거절당하면 두 배씩 오래 쉬고, 한꺼번에 온 거절은 한 번으로 센다', () => {
  let now = 0;
  const p = new Pacer(0, () => now);
  p.refused(); p.refused(); p.refused();
  now = 999; assert.equal(p.resting, true);
  now = 1000; assert.equal(p.resting, false);
  p.refused();
  now = 2999; assert.equal(p.resting, true);
  now = 3000; assert.equal(p.resting, false);
  p.accepted(); p.refused();
  now = 4000; assert.equal(p.resting, false);
});

test('1초에 8번 넘게 물으면 거절하는 TAGO에서도 40개를 모두 받고, 거절이 이어지지 않는다', async () => {
  const pacer = new Pacer(100);
  const asked: number[] = [];
  let refused = 0;
  const tago = async () => {
    const now = Date.now();
    asked.push(now);
    const busy = asked.filter((t) => now - t < 1000).length > 8;
    if (busy) refused++;
    return new Response(JSON.stringify({ response: { header: { resultCode: busy ? '23' : '00' }, body: { items: { item: [{ a: 1 }] } } } }));
  };
  const got = await Promise.allSettled(Array.from({ length: 40 }, () =>
    fetchItems('http://x', { fetch: tago, spend: () => true, pacer, hedgeMs: [] })));
  assert.equal(got.filter((g) => g.status === 'fulfilled').length, 40);
  assert.ok(refused < 15, `거절 ${refused}번`);
});
