import assert from 'node:assert/strict';
import { test } from 'node:test';
import { SharedCache, type Entry } from '../src/cache.ts';
import { buildUrl, fetchItems, parseItems } from '../src/tago.ts';

const ok = (item: unknown) => JSON.stringify({ response: { header: { resultCode: '00' }, body: { items: item === undefined ? '' : { item } } } });
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

test('응답 해석: 여러 개, 하나, 없음, 오류', () => {
  assert.equal(parseItems(ok([{ a: 1 }, { a: 2 }])).length, 2);
  assert.deepEqual(parseItems(ok({ a: 1 })), [{ a: 1 }]);
  assert.deepEqual(parseItems(ok(undefined)), []);
  assert.throws(() => parseItems(''), /빈 응답/);
  assert.throws(() => parseItems('<x>SERVICE_KEY_IS_NOT_REGISTERED_ERROR</x>'), { fatal: true });
  assert.throws(() => parseItems('{"response":{"header":{"resultCode":"99"}}}'), { fatal: false });
});

test('키 인코딩: 일반 키는 인코딩, 인코딩된 키는 그대로', () => {
  assert.match(buildUrl('p', {}, 'a+b/c=='), /serviceKey=a%2Bb%2Fc%3D%3D&/);
  assert.match(buildUrl('p', {}, 'a%2Bb'), /serviceKey=a%2Bb&/);
});

test('늦으면 하나 더 보내서 먼저 온 답을 쓴다', async () => {
  let calls = 0;
  const items = await fetchItems('u', {
    fetch: async () => { if (++calls === 1) await sleep(500); return new Response(ok([{ n: calls }])); },
    spend: () => true, hedgeMs: [30],
  });
  assert.deepEqual(items, [{ n: 2 }]);
});

test('끊기면 다시, 다 실패하면 키가 없는 오류', async () => {
  let calls = 0;
  await assert.rejects(
    fetchItems('u', { fetch: async () => { calls++; throw new Error('serviceKey=SECRET'); }, spend: () => true, maxAttempts: 3 }),
    (e: Error) => !e.message.includes('SECRET'),
  );
  assert.equal(calls, 3);
});

test('바쁘다는 답이 이어져도 될 때까지 다시 묻고, 정한 시간이 지나면 끝낸다', async () => {
  let calls = 0;
  const busy = '{"response":{"header":{"resultCode":"99"}}}';
  const items = await fetchItems('u', {
    fetch: async () => new Response(++calls < 7 ? busy : ok([{ n: calls }])), spend: () => true, hedgeMs: [], maxAttempts: 14,
  });
  assert.deepEqual(items, [{ n: 7 }]);

  calls = 0;
  await assert.rejects(
    fetchItems('u', { fetch: async () => { calls++; return new Response(busy); }, spend: () => true, hedgeMs: [], maxAttempts: 99, giveUpMs: 400 }),
    /API 오류 99/,
  );
  assert.ok(calls >= 2 && calls < 6);
});

test('한도를 다 쓰면 묻지 않는다', async () => {
  await assert.rejects(fetchItems('u', { fetch: async () => assert.fail('불림'), spend: () => false }), /한도/);
});

test('다시 묻기 몫을 다 쓰면 처음 한 번만 묻고 원래 오류를 알린다', async () => {
  let calls = 0;
  await assert.rejects(
    fetchItems('u', {
      fetch: async () => { calls++; return new Response('{"response":{"header":{"resultCode":"99"}}}'); },
      spend: (extra) => !extra, maxAttempts: 14,
    }),
    /API 오류 99/,
  );
  assert.equal(calls, 1);
});

test('공공데이터 쪽에서 한도를 넘었다고 하면 다시 묻지 않는다', () => {
  for (const body of ['API token quota exceeded', '{"response":{"header":{"resultCode":"22"}}}']) {
    assert.throws(() => parseItems(body), { fatal: true });
  }
});

test('저장: 새것은 그대로, 오래되면 먼저 주고 뒤에서 새로, 겹치면 한 번만', async () => {
  let now = 0, loads = 0, broken = false;
  const data = new Map<string, Entry>();
  const bg: Promise<unknown>[] = [];
  const c = new SharedCache({ get: (k) => data.get(k), put: (k, e) => { data.set(k, e); } }, (p) => bg.push(p), () => now);
  const load = async () => { loads++; await sleep(5); if (broken) throw new Error('x'); return `[${loads}]`; };
  const k = { fresh: 15, stale: 180 };

  const both = await Promise.all([c.get('a', k, false, load), c.get('a', k, false, load)]);
  assert.deepEqual(both.map((r) => r.json), ['[1]', '[1]']);
  now = 10_000;
  assert.deepEqual(await c.get('a', k, false, load), { age: 10, stale: false, json: '[1]' });
  now = 60_000;
  assert.deepEqual(await c.get('a', k, false, load), { age: 60, stale: true, json: '[1]' });
  assert.deepEqual(await c.get('a', k, true, load), { age: 0, stale: false, json: '[2]' });
  await Promise.all(bg);
  assert.equal(loads, 2);
  now = 120_000; broken = true;
  assert.deepEqual(await c.get('a', k, true, load), { age: 60, stale: true, json: '[2]' });
  now = 600_000;
  await assert.rejects(c.get('a', k, false, load));
});
