/** 실제 Workers 실행 환경(miniflare)에서 가짜 TAGO로 전체 흐름을 확인한다. */
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync, readdirSync, rmSync } from 'node:fs';
import { after, before, test } from 'node:test';
import { Miniflare, Response, convertV4MiniflareOptions } from 'miniflare';

let mf: Miniflare;
const calls: URL[] = [];

before(async () => {
  rmSync('dist', { recursive: true, force: true });
  execFileSync('npx', ['wrangler', 'deploy', '--dry-run', '--outdir', 'dist'], { stdio: 'pipe' });
  mf = new Miniflare(convertV4MiniflareOptions({
    modulesRoot: 'dist',
    modules: [
      { type: 'ESModule', path: 'dist/index.js' },
      ...readdirSync('dist').filter((f) => f.endsWith('.txt')).map((f) => ({ type: 'Text' as const, path: `dist/${f}` })),
    ],
    compatibilityDate: '2026-12-01',
    bindings: { TAGO_API_KEY: 'k+1', DIAG_TOKEN: 'diag' },
    durableObjects: { BUS: { className: 'BusHub', useSQLite: true } },
    outboundService: (req: { url: string }) => {
      const url = new URL(req.url);
      if (url.hostname !== 'apis.data.go.kr') return new Response('colo=ICN\n');
      calls.push(url);
      const item = url.pathname.endsWith('getSttnNoList')
        ? Array.from({ length: 2500 }, (_, i) => ({ nodeid: `N${i}`, nodenm: `정류장 ${i}`, gpslati: 36.7, gpslong: 127 }))
        : [{ routeid: 'R1', routeno: 20, arrtime: 562, nodenm: '안 쓰는 값' }];
      return new Response(JSON.stringify({ response: { header: { resultCode: '00' }, body: { items: { item } } } }));
    },
  }));
  await mf.ready;
});
after(() => mf?.dispose());

const get = async (path: string, headers: Record<string, string> = {}) => {
  const res = await mf.dispatchFetch(`http://x${path}`, { headers });
  return { status: res.status, body: (await res.json()) as any };
};

test('도착 정보: 두 번째부터는 TAGO에 묻지 않는다', async () => {
  const first = await get('/v1/arrivals?city=34040&node=ASB1');
  assert.equal(first.status, 200);
  assert.deepEqual(first.body.items, [{ routeid: 'R1', routeno: 20, arrtime: 562 }]);
  await get('/v1/arrivals?city=34040&node=ASB1');
  assert.equal(calls.length, 1);
  assert.equal(calls[0].searchParams.get('serviceKey'), 'k+1');
  assert.equal(calls[0].searchParams.get('nodeId'), 'ASB1');
});

test('도시 전체 정류장 목록', async () => {
  const r = await get('/v1/stops?city=34010');
  assert.equal(r.body.items.length, 2500);
});

test('시간표는 TAGO에 묻지 않고 준다', async () => {
  const n = calls.length;
  const r = await get('/v1/timetables?city=34040');
  assert.equal(r.status, 200);
  assert.ok(r.body.items.some((t: any) => t.routeid === 'ASB288000235' && t.times.includes('13:40')));
  const c = await get('/v1/timetables?city=34010');
  assert.ok(c.body.items.some((t: any) => t.routeid === 'CAB285000001' && t.times.includes('06:20') && t.note));
  assert.equal(calls.length, n);
});

test('잘못된 요청은 TAGO에 보내지 않는다', async () => {
  const n = calls.length;
  assert.equal((await get('/v1/arrivals?city=11&node=ASB1')).status, 400);
  assert.equal((await get('/v1/arrivals?city=34040&node=a%26b')).status, 400);
  assert.equal((await get('/v1/constructor?city=34040')).status, 404);
  assert.equal((await get('/diag/worker?city=34040&node=ASB1')).status, 404);
  assert.equal(calls.length, n);
});

test('측정용 주소와 사용량', async () => {
  const h = { authorization: 'Bearer diag' };
  for (const from of ['worker', 'hub']) {
    const r = await get(`/diag/${from}?city=34040&node=ASB1`, h);
    assert.equal(r.body.ok, true);
    assert.equal(r.body.colo, 'ICN');
  }
  const usage = Object.values((await get('/diag/usage', h)).body);
  assert.deepEqual(usage, [2, 1]);
});

test('개인정보처리방침: 앱과 같은 글을 웹 페이지로 보여준다', async () => {
  const source = readFileSync('../assets/privacy.txt', 'utf8');
  const res = await mf.dispatchFetch('http://x/privacy');
  const html = await res.text();
  // 운영자와 메일을 적기 전에는 공개하지 않는다
  if (source.includes('(출시 전에 적을 예정)')) return assert.equal(res.status, 404);
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type')!, /text\/html/);
  assert.match(html, /<h1>아산·천안 버스 개인정보처리방침<\/h1>/);
  assert.match(html, /<a href="https:\/\/osmfoundation.org\/wiki\/Privacy_Policy">/);
});
