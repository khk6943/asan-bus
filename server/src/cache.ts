import type { Kind } from './kinds.ts';

export interface Entry { at: number; json: string }
export interface Store {
  get(key: string): Entry | undefined;
  put(key: string, entry: Entry): void;
}
export interface Result {
  /** 받은 지 몇 초 됐는지. 앱이 남은 시간에서 뺀다. */
  age: number;
  /** true면 오래된 정보. 앱이 wait=1로 다시 물으면 새 정보를 받는다. */
  stale: boolean;
  json: string;
}

/** 저장해 둔 답을 먼저 주고, 같은 요청이 겹치면 TAGO에는 한 번만 묻는다. */
export class SharedCache {
  private inFlight = new Map<string, Promise<Entry>>();
  private store: Store;
  private background: (p: Promise<unknown>) => void;
  private now: () => number;

  constructor(store: Store, background: (p: Promise<unknown>) => void, now: () => number = Date.now) {
    this.store = store;
    this.background = background;
    this.now = now;
  }

  async get(key: string, kind: Pick<Kind, 'fresh' | 'stale'>, wait: boolean, load: (urgent: boolean) => Promise<string>): Promise<Result> {
    const hit = this.store.get(key);
    const age = hit ? (this.now() - hit.at) / 1000 : Infinity;
    if (hit && age <= kind.fresh) return this.result(hit, false);

    // 보여줄 정보가 아예 없을 때만 급하다
    const usable = age <= kind.stale;
    const refresh = this.refresh(key, () => load(!usable));
    if (hit && usable) {
      if (!wait) {
        this.background(refresh.catch(() => {}));
        return this.result(hit, true);
      }
      return refresh.then((e) => this.result(e, false), () => this.result(hit, true));
    }
    return this.result(await refresh, false);
  }

  /** 마지막으로 받은 답. 얼마나 오래됐는지 따지지 않는다. */
  last(key: string): Entry | undefined {
    return this.store.get(key);
  }

  /** 저장된 답이 maxAge(초) 안의 것이면 준다. TAGO에는 묻지 않는다. */
  peek(key: string, maxAge: number): string | undefined {
    const hit = this.store.get(key);
    return hit && (this.now() - hit.at) / 1000 <= maxAge ? hit.json : undefined;
  }

  private refresh(key: string, load: () => Promise<string>): Promise<Entry> {
    let p = this.inFlight.get(key);
    if (!p) {
      p = load()
        .then((json) => {
          const entry = { at: this.now(), json };
          this.store.put(key, entry);
          return entry;
        })
        .finally(() => this.inFlight.delete(key));
      this.inFlight.set(key, p);
    }
    return p;
  }

  private result(e: Entry, stale: boolean): Result {
    return { age: Math.max(0, Math.round((this.now() - e.at) / 1000)), stale, json: e.json };
  }
}
