import { DurableObject } from 'cloudflare:workers';
import { SharedCache, type Result } from './cache.ts';
import { CITIES, KINDS, pick, type Kind } from './kinds.ts';
import { dropPassed, markNoTime, markSince, nearRoutes, tooFast, unlistedBuses, withoutSince } from './passed.ts';
import { privacyPage } from './privacy.ts';
import { TagoError, buildUrl, fetchItems, parseItems, type Item } from './tago.ts';
import { HOLIDAYS, TIMETABLES, mayBeRunning } from './timetables.ts';

interface Env {
  BUS: DurableObjectNamespace<BusHub>;
  TAGO_API_KEY?: string;
  DIAG_TOKEN?: string;
}

/** TAGO 개발계정 한도를 API마다 하루 10,000번으로 보고 조금 남겨 둔다. */
const DAILY_BUDGET = 9500;
/** 이만큼 쓴 뒤에는 다시 묻기·겹쳐 묻기를 멈춘다. 공공데이터 서버가 오래 아픈 날에도 저녁까지 한 번씩은 물을 수 있게 남긴다. */
const RETRY_BUDGET = 7000;
/** 지나간 버스를 가려내려고 버스 위치를 묻는 것은 이만큼까지만. 노선 화면이 쓸 몫을 남긴다. */
const VERIFY_BUDGET = 7000;
/** 지나간 버스를 가려낼 때 쓰는 위치는 노선 화면보다 조금 더 오래된 것도 괜찮다 */
const VERIFY_LOCATION = { fresh: 25, stale: 60 };
/** 7분보다 멀리 있는 버스의 노선은 위치를 덜 자주 묻고, 하루 사용량이 이만큼이면 멈춘다 */
const FAR_LOCATION = { fresh: 90, stale: 180 };
const FAR_BUDGET = 6000;
/** 정류장 하나에 답하면서 위치를 물을 먼 노선 수, 동시에 묻는 수 (한꺼번에 많이 물으면 TAGO가 거절한다) */
const MAX_FAR_ROUTES = 12;
const AT_ONCE = 4;
/** 도착 정보에 없는 노선의 버스를 위치에서 찾는 것은 하루 사용량이 이만큼일 때까지 */
const UNLISTED_BUDGET = 5000;
/** 버스 위치를 이만큼만 기다린다. 늦으면 도착 정보를 그대로 준다. */
const VERIFY_WAIT_MS = 5000;
/** 한 IP가 1분에 물을 수 있는 횟수. 통신사는 여러 폰이 IP를 같이 쓰므로 넉넉하게. */
const PER_IP_PER_MINUTE = 240;

type Reply = { status: number; body: string };
const failure = (status: number, error: string): Reply => ({ status, body: JSON.stringify({ error }) });

/** 모든 요청이 모이는 한 곳. 저장·중복 제거·하루 사용량을 맡는다. */
export class BusHub extends DurableObject<Env> {
  private sql: SqlStorage;
  private cache: SharedCache;
  private minute = 0;
  private hits = new Map<string, number>();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec('CREATE TABLE IF NOT EXISTS cache (key TEXT PRIMARY KEY, at INTEGER NOT NULL, json TEXT NOT NULL) WITHOUT ROWID');
    this.sql.exec('CREATE TABLE IF NOT EXISTS usage (key TEXT PRIMARY KEY, calls INTEGER NOT NULL) WITHOUT ROWID');
    this.cache = new SharedCache(
      {
        get: (key) => this.sql.exec<{ at: number; json: string }>('SELECT at, json FROM cache WHERE key = ?', key).toArray()[0],
        put: (key, e) => { this.sql.exec('INSERT OR REPLACE INTO cache (key, at, json) VALUES (?, ?, ?)', key, e.at, e.json); },
      },
      (p) => ctx.waitUntil(p),
    );
  }

  async query(name: string, city: string, id: string, wait: boolean, ip: string): Promise<Reply> {
    const apiKey = this.env.TAGO_API_KEY?.trim();
    if (!apiKey) return failure(503, '서버에 API 키가 없음');
    if (this.tooMany(ip)) return failure(429, '요청이 너무 많음');

    try {
      let r = await this.load(name, city, id, wait, apiKey);
      if (name === 'arrivals') r = await this.withoutPassed(r, city, id, wait, apiKey);
      return { status: 200, body: `{"age":${r.age},"stale":${r.stale},"items":${r.json}}` };
    } catch (e) {
      const why = e instanceof TagoError ? e.message : '서버 오류';
      this.count(`실패 ${name} ${why}`);
      return failure(502, why);
    }
  }

  private load(name: string, city: string, id: string, wait: boolean, apiKey: string, age: Pick<Kind, 'fresh' | 'stale'> = KINDS[name]): Promise<Result> {
    const kind = KINDS[name];
    const params: Record<string, string> = { cityCode: city, numOfRows: String(kind.rows), pageNo: '1' };
    if (kind.id) params[kind.id[1]] = id;
    const isList = !kind.id;
    const key = `${name}:${city}:${id}`;
    return this.cache.get(key, age, wait, async (urgent) => {
      const items = await fetchItems(buildUrl(kind.path, params, apiKey), {
        fetch: (url, init) => fetch(url, init),
        spend: (extra) => this.spend(kind.api, extra ? RETRY_BUDGET : DAILY_BUDGET),
        // 전체 목록은 커서 오래 걸린다. 중복 요청 없이 기다린다.
        // 보여줄 게 없어 사용자가 기다릴 때는 더 일찍, 더 여러 번 묻는다.
        ...(isList ? { timeoutMs: 40000, hedgeMs: [] } : urgent ? { hedgeMs: [400, 1200, 2500], maxAttempts: 14 } : { hedgeMs: [4000] }),
      });
      if (isList && items.length === 0) throw new TagoError('목록이 비어 있음');
      const picked = pick(items, kind.fields);
      if (name !== 'arrivals') return JSON.stringify(picked);
      const before = this.cache.last(key);
      return JSON.stringify(markSince(picked, before && { at: before.at, items: JSON.parse(before.json) }, Date.now()));
    });
  }

  /**
   * 도착 정보에서 이미 지나간 버스를 뺀다. 버스 위치가 아직 없으면 기다리게 하지 않고 stale로 답한다.
   * 그러면 앱이 먼저 보여준 뒤 wait=1로 다시 묻고, 그때 위치를 받아서 맞춘다.
   */
  private async withoutPassed(r: Result, city: string, node: string, wait: boolean, apiKey: string): Promise<Result> {
    let items: Item[] = JSON.parse(r.json);
    const at = Date.now() - r.age * 1000;
    const routes = nearRoutes(items);
    for (const route of new Set(items.filter(tooFast).map((a) => String(a.routeid)))) {
      const key = `route-stops:${city}:${route}`;
      const stops = this.cache.peek(key, KINDS['route-stops'].stale);
      if (stops) items = [...items.filter((a) => a.routeid !== route), ...markNoTime(items.filter((a) => a.routeid === route), JSON.parse(stops), node)];
      // 정류장 목록은 거의 안 바뀐다. 뒤에서 받아 두면 다음 답부터 쓴다.
      else if (this.used('route') < VERIFY_BUDGET) this.ctx.waitUntil(this.load('route-stops', city, route, false, apiKey).catch(() => {}));
    }
    let unverified = false;
    const canAsk = this.used('location') < VERIFY_BUDGET && this.used('route') < VERIFY_BUDGET;
    const saved = (route: string, busAge: number) => {
      const buses = this.cache.peek(`buses:${city}:${route}`, busAge);
      const stops = this.cache.peek(`route-stops:${city}:${route}`, KINDS['route-stops'].stale);
      return buses && stops ? { route, buses, stops } : null;
    };
    // 먼 버스도 정류장 수가 몇 분씩 늦어서 노선 화면과 달라 보인다. 가까운 노선 다음에 덜 자주 묻는다.
    const byTime = [...items].sort((a, b) => Number(a.arrtime) - Number(b.arrtime)).map((a) => String(a.routeid));
    const others = [...new Set(byTime)].filter((route) => !routes.includes(route));
    const far = canAsk && this.used('location') < FAR_BUDGET ? others.slice(0, MAX_FAR_ROUTES) : [];
    // 도착 정보에 없는 노선도 버스가 오고 있을 수 있다. 요즘 떠난 버스가 있을 만한 노선만 본다.
    const listed = new Set(items.map((a) => a.routeid));
    const here: Item[] = JSON.parse(this.cache.peek(`stop-routes:${city}:${node}`, KINDS['stop-routes'].stale) ?? '[]');
    const missing = here.filter((h) => !listed.has(h.routeid) && mayBeRunning(String(h.routeid), koreanMinute()));
    const queue = [
      ...(canAsk ? routes.map((route) => ({ route, age: VERIFY_LOCATION })) : []),
      ...far.map((route) => ({ route, age: FAR_LOCATION })),
      ...(canAsk && this.used('location') < UNLISTED_BUDGET ? missing.map((m) => ({ route: String(m.routeid), age: FAR_LOCATION })) : []),
    ];
    if (wait) {
      const ask = async () => {
        for (let q = queue.shift(); q; q = queue.shift()) {
          const { route, age } = q;
          await Promise.all([
            this.load('buses', city, route, true, apiKey, age),
            this.load('route-stops', city, route, false, apiKey),
          ]).catch(() => {});
        }
      };
      // 늦으면 받은 것만으로 답하고, 나머지는 뒤에서 받아 다음 답에 쓴다
      const all = Promise.all(Array.from({ length: AT_ONCE }, ask));
      this.ctx.waitUntil(all);
      await Promise.race([all, new Promise((done) => setTimeout(done, VERIFY_WAIT_MS))]);
    } else unverified = queue.some((q) => !saved(q.route, q.age.stale));
    // 지나간 버스는 되돌아오지 않으므로 조금 오래된 위치라도 쓴다
    const known = [...routes, ...others].map((route) => saved(route, KINDS.arrivals.stale));
    const done: Item[] = [];
    for (const k of known) {
      if (!k) continue;
      const mine = items.filter((a) => a.routeid === k.route);
      const right = dropPassed(mine, JSON.parse(k.buses), JSON.parse(k.stops), node, at, !!saved(k.route, VERIFY_LOCATION.stale));
      items = items.filter((a) => a.routeid !== k.route);
      done.push(...right);
      // 적혀 있던 버스가 다 지나갔으면 그다음 버스를 위치에서 찾는다
      if (right.length === 0 && mine.length > 0 && saved(k.route, VERIFY_LOCATION.stale)) {
        done.push(...unlistedBuses(mine[0], JSON.parse(k.buses), JSON.parse(k.stops), node, 2));
      }
    }
    for (const m of missing) {
      const route = String(m.routeid);
      const fresh = saved(route, VERIFY_LOCATION.stale);
      const k = fresh ?? saved(route, FAR_LOCATION.stale);
      // 오래된 위치에서 가까웠던 버스는 벌써 지나갔을 수 있다
      if (k) done.push(...unlistedBuses(m, JSON.parse(k.buses), JSON.parse(k.stops), node, fresh ? 2 : 5));
    }
    items = [...items.map((a) => withoutSince(a, at)), ...done];
    // 앱은 더 나중에 받은 답만 쓴다. 곧 올 맞춘 답이 반올림 때문에 밀리지 않게 3초 앞선 것으로 답한다.
    return { age: r.age + (unverified ? 3 : 0), stale: r.stale || unverified, json: JSON.stringify(items) };
  }

  private count(what: string): void {
    this.sql.exec('INSERT INTO usage (key, calls) VALUES (?, 1) ON CONFLICT (key) DO UPDATE SET calls = calls + 1', `${koreanDay()}:${what}`);
  }

  usage(): Record<string, number> {
    const rows = this.sql.exec<{ key: string; calls: number }>('SELECT key, calls FROM usage WHERE key LIKE ?', `${koreanDay()}:%`);
    return Object.fromEntries(rows.toArray().map((r) => [r.key, r.calls]));
  }

  async probe(city: string, node: string) {
    if (!this.spend('arrival')) return { error: '하루 사용 한도 초과' };
    return probeTago(this.env, city, node);
  }

  /** 오늘 이 API를 쓴 횟수 */
  private used(api: string): number {
    return this.sql.exec<{ calls: number }>('SELECT calls FROM usage WHERE key = ?', `${koreanDay()}:${api}`).toArray()[0]?.calls ?? 0;
  }

  /** 하루 한도 안이면 한 번 쓴 것으로 기록한다. */
  private spend(api: string, limit = DAILY_BUDGET): boolean {
    const day = koreanDay();
    const key = `${day}:${api}`;
    const used = this.used(api);
    if (used >= limit) return false;
    if (used === 0) {
      // 새 날의 첫 호출 때 지난 기록과 다시 쓰지 않을 답을 지운다
      this.sql.exec('DELETE FROM usage WHERE key < ?', day);
      const now = Date.now();
      for (const [name, k] of Object.entries(KINDS)) {
        this.sql.exec('DELETE FROM cache WHERE key LIKE ? AND at < ?', `${name}:%`, now - k.stale * 1000);
      }
    }
    this.sql.exec('INSERT OR REPLACE INTO usage (key, calls) VALUES (?, ?)', key, used + 1);
    return true;
  }

  private tooMany(ip: string): boolean {
    const minute = Math.floor(Date.now() / 60000);
    if (minute !== this.minute) {
      this.minute = minute;
      this.hits.clear();
    }
    const n = (this.hits.get(ip) ?? 0) + 1;
    this.hits.set(ip, n);
    return n > PER_IP_PER_MINUTE;
  }
}

/** 한국 날짜 (TAGO 한도는 한국 날짜로 바뀐다고 본다) */
const koreanDay = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(0, 10);

/** 한국 시각으로 자정부터 몇 분 */
const koreanMinute = () => Math.floor((Date.now() + 9 * 3600_000) / 60000) % 1440;

/** TAGO에 딱 한 번 묻고 걸린 시간을 잰다. 어느 위치에서 실행됐는지도 알려준다. */
async function probeTago(env: Env, city: string, node: string) {
  const trace = await fetch('https://www.cloudflare.com/cdn-cgi/trace').then((r) => r.text()).catch(() => '');
  const colo = /colo=(\w+)/.exec(trace)?.[1] ?? '?';
  const k = KINDS.arrivals;
  const url = buildUrl(k.path, { cityCode: city, nodeId: node, numOfRows: '100' }, env.TAGO_API_KEY?.trim() ?? '');
  const start = Date.now();
  try {
    const res = await fetch(url, { signal: AbortSignal.timeout(20000) });
    const items = parseItems(await res.text());
    return { colo, ok: true, ms: Date.now() - start, buses: items.length };
  } catch (e) {
    const why = e instanceof TagoError ? e.message : e instanceof Error ? e.name : '?';
    return { colo, ok: false, ms: Date.now() - start, why };
  }
}

const reply = (r: Reply) =>
  new Response(r.body, { status: r.status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    const url = new URL(req.url);
    if (req.method !== 'GET') return reply(failure(405, 'GET만 가능'));
    if (url.pathname === '/privacy') return privacyPage();
    const hub = env.BUS.get(env.BUS.idFromName('main'), { locationHint: 'apac' });

    const city = url.searchParams.get('city') ?? '';
    if (url.pathname.startsWith('/diag/')) {
      if (!env.DIAG_TOKEN || req.headers.get('authorization') !== `Bearer ${env.DIAG_TOKEN}`) return reply(failure(404, '없는 주소'));
      if (url.pathname === '/diag/usage') return reply({ status: 200, body: JSON.stringify(await hub.usage()) });
      const node = url.searchParams.get('node') ?? '';
      const out = url.pathname === '/diag/worker' ? await probeTago(env, city, node) : await hub.probe(city, node);
      return reply({ status: 200, body: JSON.stringify(out) });
    }

    const name = /^\/v1\/([a-z-]+)$/.exec(url.pathname)?.[1] ?? '';
    // 시간표는 코드에 들어 있어서 TAGO에 묻지 않는다
    if (name === 'timetables' && CITIES.includes(city)) {
      return reply({ status: 200, body: JSON.stringify({ age: 0, stale: false, holidays: HOLIDAYS, items: TIMETABLES[city] ?? [] }) });
    }
    if (!Object.hasOwn(KINDS, name)) return reply(failure(404, '없는 주소'));
    if (!CITIES.includes(city)) return reply(failure(400, 'city가 잘못됨'));
    const idName = KINDS[name].id?.[0];
    const id = idName ? url.searchParams.get(idName) ?? '' : '';
    if (idName && !/^[A-Za-z0-9]{3,30}$/.test(id)) return reply(failure(400, `${idName}가 잘못됨`));

    const wait = url.searchParams.get('wait') === '1';
    return reply(await hub.query(name, city, id, wait, req.headers.get('cf-connecting-ip') ?? '?'));
  },
} satisfies ExportedHandler<Env>;
