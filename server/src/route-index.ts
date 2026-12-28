import type { Item } from './tago.ts';
import type { Sql } from './warm.ts';

/** 노선이 서는 정류장은 거의 안 바뀐다 */
const KEEP_MS = 7 * 24 * 3600_000;
/** 빈 목록은 TAGO가 잘못 준 것일 수 있어서 이만큼 뒤에 다시 받는다 */
const EMPTY_KEEP_MS = 6 * 3600_000;

/**
 * 노선마다 서는 정류장을 모아 두고 거꾸로 "이 정류장에 서는 노선"을 찾는다.
 * 처음 여는 정류장도 TAGO를 기다리지 않고 노선 목록을 보여줄 수 있다.
 */
export class RouteIndex {
  private sql: Sql;

  constructor(sql: Sql) {
    this.sql = sql;
    sql.exec('CREATE TABLE IF NOT EXISTS route_nodes (city TEXT, route TEXT, at INTEGER NOT NULL, nodes TEXT NOT NULL, PRIMARY KEY (city, route)) WITHOUT ROWID');
  }

  put(city: string, route: string, stops: Item[], now: number): void {
    const nodes = ` ${stops.map((s) => s.nodeid).join(' ')} `;
    this.sql.exec('INSERT OR REPLACE INTO route_nodes (city, route, at, nodes) VALUES (?, ?, ?, ?)', city, route, stops.length > 0 ? now : now - KEEP_MS + EMPTY_KEEP_MS, nodes);
  }

  /** 아직 모으지 않았거나 모은 지 오래된 노선 */
  missing(city: string, routes: Item[], now: number): string[] {
    const have = new Set(this.sql.exec('SELECT route FROM route_nodes WHERE city = ? AND at > ?', city, now - KEEP_MS).toArray().map((r) => r.route));
    return routes.map((r) => String(r.routeid)).filter((id) => !have.has(id));
  }

  /** 이 정류장에 서는 노선. 덜 모았으면 빠진 노선이 있을 수 있으므로 null. */
  routesAt(city: string, node: string, routes: Item[]): Item[] | null {
    const rows = this.sql.exec('SELECT route, instr(nodes, ?) AS here FROM route_nodes WHERE city = ?', ` ${node} `, city).toArray();
    const here = new Map(rows.map((r) => [r.route, Number(r.here) > 0]));
    if (routes.length === 0 || routes.some((r) => !here.has(String(r.routeid)))) return null;
    const found = routes.filter((r) => here.get(String(r.routeid)));
    return found.length > 0 ? found : null;
  }
}
