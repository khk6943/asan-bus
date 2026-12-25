/**
 * 미리 받아 둘 정류장을 고른다. TAGO는 한 번 묻는 데 몇 초씩 걸려서, 열기 전에 받아 둬야 바로 보인다.
 * 정류장마다 언제 열렸는지만 저장하고, 누가 열었는지는 저장하지 않는다.
 */

const HOUR = 3600_000;
/** 연 기록을 두는 날 수 */
const KEEP_DAYS = 7;
/** 이 시간 안에 열린 정류장은 버스를 기다리며 다시 열 수 있다 */
const RECENT_MS = 20 * 60_000;
/** 비슷한 시각에 열린 날이 이만큼 되면 오늘도 열 것으로 본다 */
const HABIT_DAYS = 2;
/** 한꺼번에 챙기는 정류장 수 */
const MAX_STOPS = 20;
/** 같은 정류장을 계속 보는 동안 기록은 이만큼 띄워서 쓴다 */
const NOTE_EVERY_MS = 60_000;

/** 한국 시각으로 센 시간 번호. 24로 나눈 몫이 날짜, 나머지가 몇 시. */
const slotOf = (now: number) => Math.floor((now + 9 * HOUR) / HOUR);

export interface Sql {
  exec(query: string, ...args: (string | number)[]): { toArray(): Record<string, unknown>[] };
}

export class WarmStops {
  private noted = new Map<string, number>();
  private sql: Sql;

  constructor(sql: Sql) {
    this.sql = sql;
    sql.exec('CREATE TABLE IF NOT EXISTS opens (stop TEXT, slot INTEGER, at INTEGER NOT NULL, PRIMARY KEY (stop, slot)) WITHOUT ROWID');
  }

  /** 정류장이 열렸다. 방금 적었으면 다시 쓰지 않고 false. */
  note(stop: string, now: number): boolean {
    if (now - (this.noted.get(stop) ?? 0) < NOTE_EVERY_MS) return false;
    if (this.noted.size > 1000) this.noted.clear();
    this.noted.set(stop, now);
    this.sql.exec('INSERT OR REPLACE INTO opens (stop, slot, at) VALUES (?, ?, ?)', stop, slotOf(now), now);
    return true;
  }

  /** 지금 미리 받아 둘 정류장 (방금 열린 곳 먼저, 그다음 이 시각에 자주 열리는 곳) */
  targets(now: number): string[] {
    const slot = slotOf(now);
    const recent = this.sql.exec('SELECT stop, MAX(at) AS last FROM opens WHERE at > ? GROUP BY stop ORDER BY last DESC LIMIT ?', now - RECENT_MS, MAX_STOPS);
    const habit = this.sql.exec(
      `SELECT stop, COUNT(DISTINCT slot / 24) AS days FROM opens
       WHERE slot > ? AND ABS(slot % 24 - ?) <= 1 GROUP BY stop HAVING days >= ? ORDER BY days DESC, stop LIMIT ?`,
      slot - KEEP_DAYS * 24, slot % 24, HABIT_DAYS, MAX_STOPS);
    const all = [...recent.toArray(), ...habit.toArray()].map((r) => String(r.stop));
    return [...new Set(all)].slice(0, MAX_STOPS);
  }

  forgetOld(now: number): void {
    this.sql.exec('DELETE FROM opens WHERE slot <= ?', slotOf(now) - KEEP_DAYS * 24);
  }
}

/** 다음 정각. 자주 열리는 시각이 바뀌는 때다. */
export const nextHour = (now: number) => (Math.floor(now / HOUR) + 1) * HOUR;
