import { DurableObject } from 'cloudflare:workers';
import { SharedCache, type Result } from './cache.ts';
import { CITIES, KINDS, pick, type Kind } from './kinds.ts';
import { type Vanished, dropPassed, markNoTime, markSince, nearRoutes, oddRoutes, unlistedBuses, trackVanished, withoutSince } from './passed.ts';
import { Pacer } from './pace.ts';
import { privacyPage } from './privacy.ts';
import { TagoError, buildUrl, fetchItems, parseItems, type Item } from './tago.ts';
import { RouteIndex } from './route-index.ts';
import { HOLIDAYS, koreaDate, mayBeRunning, timetablesOn } from './timetables.ts';
import { WarmStops, nextHour } from './warm.ts';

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
const VERIFY_BUDGET = 8500;
/** 지나간 버스를 가려낼 때 쓰는 위치는 노선 화면보다 조금 더 오래된 것도 괜찮다 */
const VERIFY_LOCATION = { fresh: 25, stale: 60 };
/** 7분보다 멀리 있는 버스의 노선은 위치를 덜 자주 묻고, 하루 사용량이 이만큼이면 멈춘다 */
const FAR_LOCATION = { fresh: 90, stale: 180 };
const FAR_BUDGET = 7500;
/** 정류장 하나에 답하면서 위치를 물을 먼 노선 수, 동시에 묻는 수 (한꺼번에 많이 물으면 TAGO가 거절한다) */
const MAX_FAR_ROUTES = 12;
const AT_ONCE = 4;
/** 버스 위치는 정류장 하나에 많게는 수십 번 묻는다. 여러 사람이 함께 열어도 1초에 10번쯤만 묻게 띄운다. */
const LOCATION_GAP_MS = 100;
/** 도착 정보에 없는 노선의 버스를 위치에서 찾는 것은 하루 사용량이 이만큼일 때까지 */
const UNLISTED_BUDGET = 6500;
/** 버스 위치를 이만큼만 기다린다. 늦으면 도착 정보를 그대로 준다. */
const VERIFY_WAIT_MS = 5000;
/** 갖고 있던 도착 정보는 이미 지나간 버스를 담고 있기 쉽다. 가까운 버스의 위치를 이만큼은 기다려 맞춘 뒤 보여준다. */
const HELD_WAIT_MS = 2000;
/** 자주 여는 정류장을 미리 받아 두는 것은 하루 사용량이 이만큼일 때까지. 사람이 열 때 쓸 몫을 남긴다. */
const WARM_BUDGET = 4500;
/** 받은 지 이만큼(초) 지나면 미리 다시 받는다. 3분이 지나면 보여줄 수 없으므로 한두 번 실패할 여유를 둔다. */
const WARM_AGE = 100;
const WARM_EVERY_MS = 30_000;
/** 노선마다 서는 정류장을 모아 두는 것은 하루 사용량이 이만큼일 때까지, 한 번에 이만큼씩 */
const INDEX_BUDGET = 3000;
const INDEX_AT_ONCE = 2;
/** 이만큼의 정류장까지는 처음부터 세 번 겹쳐 묻는다. 더 많이 한꺼번에 물으면 TAGO가 거절한다. */
const EAGER_LOADS = 2;
/** 노선·정류장 정보로 빈 답을 받았으면 이만큼(초)만 믿는다 */
const EMPTY_FRESH = 600;
/** 한 IP가 1분에 물을 수 있는 횟수. 통신사는 여러 폰이 IP를 같이 쓰므로 넉넉하게. */
const PER_IP_PER_MINUTE = 240;

/** 위치를 물어볼 노선과, 얼마나 오래된 위치까지 괜찮은지 */
type Verify = { route: string; age: Pick<Kind, 'fresh' | 'stale'> };
type Reply = { status: number; body: string };
const failure = (status: number, error: string): Reply => ({ status, body: JSON.stringify({ error }) });

/** 모든 요청이 모이는 한 곳. 저장·중복 제거·하루 사용량을 맡는다. */
export class BusHub extends DurableObject<Env> {
  private sql: SqlStorage;
  private cache: SharedCache;
  private minute = 0;
  private hits = new Map<string, number>();
  private awake = false;
  private warm: WarmStops;
  private routeIndex: RouteIndex;
  /** 급하게 받는 중인 도착 정보 수 */
  private urgentLoads = 0;
  /** 정류장마다 버스 위치를 묻는 중인 일 */
  private asking = new Map<string, Promise<void>>();
  /** API마다 묻는 속도 */
  private pacers: Record<Kind['api'], Pacer> = {
    arrival: new Pacer(0), route: new Pacer(0), location: new Pacer(LOCATION_GAP_MS), stop: new Pacer(0),
  };
  /** 노선마다 위치에서 사라진 버스. 잊어버려도 버스를 빼지 않을 뿐이라 저장하지 않는다. */
  private vanished = new Map<string, Vanished[]>();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec('CREATE TABLE IF NOT EXISTS cache (key TEXT PRIMARY KEY, at INTEGER NOT NULL, json TEXT NOT NULL) WITHOUT ROWID');
    this.sql.exec('CREATE TABLE IF NOT EXISTS usage (key TEXT PRIMARY KEY, calls INTEGER NOT NULL) WITHOUT ROWID');
    this.warm = new WarmStops(this.sql);
    this.routeIndex = new RouteIndex(this.sql);
    this.cache = new SharedCache(
      {
        get: (key) => this.sql.exec<{ at: number; json: string }>('SELECT at, json FROM cache WHERE key = ?', key).toArray()[0],
        put: (key, e) => { this.sql.exec('INSERT OR REPLACE INTO cache (key, at, json) VALUES (?, ?, ?)', key, e.at, e.json); },
      },
      (p) => ctx.waitUntil(p),
    );
  }

  async query(name: string, city: string, id: string, wait: boolean, ip: string, quiet = false): Promise<Reply> {
    const apiKey = this.env.TAGO_API_KEY?.trim();
    if (!apiKey) return failure(503, '서버에 API 키가 없음');
    if (this.tooMany(ip)) return failure(429, '요청이 너무 많음');

    if (!this.awake) {
      this.awake = true;
      this.ctx.waitUntil(this.wakeWithin(WARM_EVERY_MS));
    }
    try {
      if (name === 'arrivals') {
        if (!quiet && this.warm.note(`${city}:${id}`, Date.now())) this.ctx.waitUntil(this.wakeWithin(WARM_EVERY_MS));
        // 새 도착 정보를 기다리는 동안, 알고 있는 노선의 버스 위치를 함께 묻는다
        const key = `arrivals:${city}:${id}`;
        const known = this.cache.peek(key, KINDS.arrivals.stale);
        if (known && !this.cache.peek(key, KINDS.arrivals.fresh)) this.ctx.waitUntil(this.askLocations(this.toVerify(JSON.parse(known), city, id).queue, city, id, apiKey));
      }
      let r = (name === 'stop-routes' && this.knownRoutes(city, id, apiKey)) || await this.load(name, city, id, wait, apiKey);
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
    // 처음부터 비어 있었으면 하루 종일 비어 보이지 않게 곧 다시 묻는다
    const empty = this.cache.last(key)?.json === '[]';
    const keep = empty ? { fresh: Math.min(age.fresh, EMPTY_FRESH), stale: age.stale } : age;
    return this.cache.get(key, keep, wait, async (urgent) => {
      const cold = urgent && name === 'arrivals';
      const eager = cold && this.urgentLoads < EAGER_LOADS;
      if (cold) this.urgentLoads++;
      const items = await fetchItems(buildUrl(kind.path, params, apiKey), {
        fetch: (url, init) => fetch(url, init),
        pacer: this.pacers[kind.api],
        spend: (extra) => this.spend(kind.api, extra ? RETRY_BUDGET : DAILY_BUDGET),
        // 전체 목록은 커서 오래 걸린다. 중복 요청 없이 기다린다.
        // 보여줄 게 없어 사용자가 기다릴 때는 더 일찍, 더 여러 번 묻는다.
        ...(isList ? { timeoutMs: 40000, hedgeMs: [] } : urgent ? { hedgeMs: eager ? [0, 0, 800, 2500] : [400, 1200, 2500], maxAttempts: 14 } : { hedgeMs: [4000] }),
      }).finally(() => { if (cold) this.urgentLoads--; });
      if (isList && items.length === 0) throw new TagoError('목록이 비어 있음');
      const picked = pick(items, kind.fields);
      const before = this.cache.last(key);
      // 노선·정류장 정보가 갑자기 비면 TAGO가 잘못 준 것으로 보고, 전에 받은 것을 계속 쓴다
      if (kind.fresh >= EMPTY_FRESH && items.length === 0 && before && before.json !== '[]') throw new TagoError('빈 목록');
      if (name === 'buses') {
        const route = `${city}:${id}`;
        const gone = trackVanished(this.vanished.get(route) ?? [], before && { at: before.at, items: JSON.parse(before.json) }, picked, Date.now());
        if (gone.length > 0) this.vanished.set(route, gone);
        else this.vanished.delete(route);
      }
      if (name !== 'arrivals') return JSON.stringify(picked);
      return JSON.stringify(markSince(picked, before && { at: before.at, items: JSON.parse(before.json) }, Date.now()));
    });
  }

  /** 처음 여는 정류장의 노선 목록. 모아 둔 것으로 바로 답하고 진짜 목록은 뒤에서 받는다. */
  private knownRoutes(city: string, node: string, apiKey: string): Result | null {
    if (this.cache.peek(`stop-routes:${city}:${node}`, KINDS['stop-routes'].stale)) return null;
    const found = this.routeIndex.routesAt(city, node, this.allRoutes(city));
    if (!found) return null;
    this.ctx.waitUntil(this.load('stop-routes', city, node, false, apiKey).catch(() => {}));
    return { age: 0, stale: true, json: JSON.stringify(found) };
  }

  private allRoutes(city: string): Item[] {
    return JSON.parse(this.cache.peek(`routes:${city}:`, KINDS.routes.stale) ?? '[]');
  }

  /** 늦어도 이 시간 안에는 alarm이 돌게 한다 */
  private async wakeWithin(ms: number): Promise<void> {
    const at = await this.ctx.storage.getAlarm();
    if (at === null || at > Date.now() + ms) await this.ctx.storage.setAlarm(Date.now() + ms);
  }

  /** 자주 여는 정류장의 도착 정보와 노선별 정류장 목록을 미리 받아 둔다. */
  async alarm(): Promise<void> {
    const now = Date.now();
    let next = nextHour(now);
    try {
      const apiKey = this.env.TAGO_API_KEY?.trim();
      if (!apiKey) return;
      this.warm.forgetOld(now);
      const stops = this.used('arrival') < WARM_BUDGET ? this.warm.targets(now) : [];
      const jobs = stops
        .filter((s) => !this.cache.peek(`arrivals:${s}`, WARM_AGE))
        .map((s) => async () => {
          const [city, node] = s.split(':');
          this.count('미리 받기');
          await this.load('arrivals', city, node, true, apiKey, { fresh: 0, stale: KINDS.arrivals.stale });
        });
      const todo = this.used('route') < INDEX_BUDGET
        ? CITIES.flatMap((city) => this.routeIndex.missing(city, this.allRoutes(city), now).map((route) => ({ city, route })))
        : [];
      // 한 노선이 계속 실패해도 다른 노선은 모이도록 아무 데서나 시작한다
      const from = Math.floor(Math.random() * todo.length);
      for (const { city, route } of todo.slice(from, from + INDEX_AT_ONCE)) {
        jobs.push(async () => {
          const r = await this.load('route-stops', city, route, false, apiKey);
          this.routeIndex.put(city, route, JSON.parse(r.json), Date.now());
        });
      }
      await Promise.all(Array.from({ length: AT_ONCE }, async () => {
        for (let job = jobs.shift(); job; job = jobs.shift()) await job().catch(() => {});
      }));
      if (stops.length > 0 || todo.length > 0) next = Math.max(now + WARM_EVERY_MS, Date.now() + 5000);
    } finally {
      // 그사이 누가 정류장을 열어 더 이른 때로 맞췄으면 그대로 둔다
      await this.wakeWithin(next - Date.now());
    }
  }

  /**
   * 도착 정보에서 이미 지나간 버스를 뺀다. 버스 위치가 아직 없으면 기다리게 하지 않고 stale로 답한다.
   * 그러면 앱이 먼저 보여준 뒤 wait=1로 다시 묻고, 그때 위치를 받아서 맞춘다.
   */
  private async withoutPassed(r: Result, city: string, node: string, wait: boolean, apiKey: string): Promise<Result> {
    let items: Item[] = JSON.parse(r.json);
    const at = Date.now() - r.age * 1000;
    for (const route of oddRoutes(items)) {
      const key = `route-stops:${city}:${route}`;
      const stops = this.cache.peek(key, KINDS['route-stops'].stale);
      if (stops) items = [...items.filter((a) => a.routeid !== route), ...markNoTime(items.filter((a) => a.routeid === route), JSON.parse(stops), node)];
      // 정류장 목록은 거의 안 바뀐다. 뒤에서 받아 두면 다음 답부터 쓴다.
      else if (this.used('route') < VERIFY_BUDGET) this.ctx.waitUntil(this.load('route-stops', city, route, false, apiKey).catch(() => {}));
    }
    let unverified = false;
    let waited = 0;
    const { routes, others, missing, queue } = this.toVerify(items, city, node);
    const saved = (route: string, busAge: number) => this.savedBuses(city, route, busAge);
    if (wait) {
      // 늦으면 받은 것만으로 답하고, 나머지는 뒤에서 받아 다음 답에 쓴다
      // 가까운 노선은 앞서 묻던 먼 노선들이 끝나기를 기다리지 않는다
      const all = Promise.all([
        this.locateAll(queue.filter((q) => q.age === VERIFY_LOCATION), city, apiKey),
        (this.asking.get(`${city}:${node}`) ?? Promise.resolve()).then(() => this.askLocations(queue, city, node, apiKey)),
      ]);
      this.ctx.waitUntil(all);
      await Promise.race([all, new Promise((done) => setTimeout(done, VERIFY_WAIT_MS))]);
    } else {
      const near = queue.filter((q) => q.age === VERIFY_LOCATION && !saved(q.route, q.age.stale));
      if (r.stale && near.length > 0) {
        const from = Date.now();
        const all = Promise.all(near.map((q) => this.locate(q, city, apiKey)));
        this.ctx.waitUntil(all);
        await Promise.race([all, new Promise((done) => setTimeout(done, HELD_WAIT_MS))]);
        waited = Math.round((Date.now() - from) / 1000);
      }
      unverified = queue.some((q) => !saved(q.route, q.age.stale));
      // 앱이 곧 wait=1로 다시 물으므로 먼저 시작해 둔다
      if (unverified) this.ctx.waitUntil(this.askLocations(queue, city, node, apiKey));
    }
    // 지나간 버스는 되돌아오지 않으므로 조금 오래된 위치라도 쓴다
    const known = [...routes, ...others].map((route) => saved(route, KINDS.arrivals.stale));
    const done: Item[] = [];
    for (const k of known) {
      if (!k) continue;
      const mine = items.filter((a) => a.routeid === k.route);
      const right = dropPassed(mine, JSON.parse(k.buses), JSON.parse(k.stops), node, at, !!saved(k.route, VERIFY_LOCATION.stale), this.vanished.get(`${city}:${k.route}`));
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
    return { age: r.age + waited + (unverified ? 3 : 0), stale: r.stale || unverified, json: JSON.stringify(items) };
  }

  /** 저장해 둔 버스 위치와 정류장 목록. 둘 다 있을 때만. */
  private savedBuses(city: string, route: string, busAge: number) {
    const buses = this.cache.peek(`buses:${city}:${route}`, busAge);
    const stops = this.cache.peek(`route-stops:${city}:${route}`, KINDS['route-stops'].stale);
    return buses && stops ? { route, buses, stops } : null;
  }

  /** 도착 정보를 맞추려고 버스 위치를 물어볼 노선들 (급한 순) */
  private toVerify(items: Item[], city: string, node: string) {
    // TAGO가 같은 답을 되풀이하는 동안에도 버스는 가까워진다. 적힌 시간만 보면 이미 가까운 버스를 멀다고 잘못 안다
    // (2026-12-24 6번: 574초/8전이라고 적혀 있었지만 3정류장 앞).
    const soon = [...new Set(items.map((a) => String(a.routeid)))].flatMap((route) => {
      const mine = items.filter((a) => a.routeid === route);
      const k = this.savedBuses(city, route, KINDS.arrivals.stale);
      return k ? dropPassed(mine, JSON.parse(k.buses), JSON.parse(k.stops), node, Date.now()) : mine.map((a) => withoutSince(a, Date.now()));
    });
    const routes = nearRoutes([...items, ...soon]);
    const canAsk = this.used('location') < VERIFY_BUDGET && this.used('route') < VERIFY_BUDGET;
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
    return { routes, others, missing, queue };
  }

  /** 한 노선의 버스 위치와 정류장 목록을 받아 둔다. 실패해도 넘어간다. */
  private async locate({ route, age }: Verify, city: string, apiKey: string): Promise<void> {
    // 너무 많이 물어 쉬는 동안에는 노선 화면이 물을 몫만 남긴다. 도착 정보는 그대로 보여준다.
    if (this.pacers.location.resting) return;
    await Promise.all([
      this.load('buses', city, route, true, apiKey, age),
      this.load('route-stops', city, route, false, apiKey),
    ]).catch(() => {});
  }

  /** 버스 위치를 묻는다. 같은 정류장에서 이미 묻는 중이면 그 일을 함께 기다린다. */
  private askLocations(queue: Verify[], city: string, node: string, apiKey: string): Promise<void> {
    const key = `${city}:${node}`;
    const running = this.asking.get(key);
    if (running) return running;
    const all = this.locateAll(queue, city, apiKey).then(() => { this.asking.delete(key); });
    this.asking.set(key, all);
    return all;
  }

  /** 앞에서부터 몇 개씩 묻는다 */
  private async locateAll(queue: Verify[], city: string, apiKey: string): Promise<void> {
    const left = [...queue];
    await Promise.all(Array.from({ length: AT_ONCE }, async () => {
      for (let q = left.shift(); q; q = left.shift()) await this.locate(q, city, apiKey);
    }));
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
      return reply({ status: 200, body: JSON.stringify({ age: 0, stale: false, holidays: HOLIDAYS, items: timetablesOn(city, koreaDate(Date.now())) }) });
    }
    if (!Object.hasOwn(KINDS, name)) return reply(failure(404, '없는 주소'));
    if (!CITIES.includes(city)) return reply(failure(400, 'city가 잘못됨'));
    const idName = KINDS[name].id?.[0];
    const id = idName ? url.searchParams.get(idName) ?? '' : '';
    if (idName && !/^[A-Za-z0-9]{3,30}$/.test(id)) return reply(failure(400, `${idName}가 잘못됨`));

    const wait = url.searchParams.get('wait') === '1';
    // 재는 스크립트는 quiet=1로 물어서 자주 여는 정류장으로 세지 않게 한다
    const quiet = url.searchParams.get('quiet') === '1';
    return reply(await hub.query(name, city, id, wait, req.headers.get('cf-connecting-ip') ?? '?', quiet));
  },
} satisfies ExportedHandler<Env>;
