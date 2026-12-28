/** 국토교통부 TAGO 버스 API 호출. */

import type { Pacer } from './pace.ts';

export type Item = Record<string, unknown>;

export class TagoError extends Error {
  /** 키 오류·사용량 초과처럼 다시 시도해도 소용없는 오류 */
  readonly fatal: boolean;
  /** 1초에 너무 많이 물어서 거절당했는지 */
  readonly tooFast: boolean;
  constructor(message: string, fatal = false, tooFast = false) {
    super(message);
    this.fatal = fatal;
    this.tooFast = tooFast;
  }
}

/** 한도 초과(22), 키 오류(30, 31, 32) */
const FATAL_CODES = ['22', '30', '31', '32'];

/** 1초에 물을 수 있는 횟수 초과 */
const TOO_FAST_CODE = '23';

const BASE = 'https://apis.data.go.kr/1613000';

export function buildUrl(path: string, params: Record<string, string>, key: string): string {
  // 인코딩된 키(%가 들어간 키)는 그대로, 일반 키는 인코딩해서 붙인다.
  const encodedKey = key.includes('%') ? key : encodeURIComponent(key);
  return `${BASE}/${path}?serviceKey=${encodedKey}&${new URLSearchParams({ ...params, _type: 'json' })}`;
}

/**
 * TAGO JSON 응답에서 item 목록을 꺼낸다.
 * 결과가 없으면 items가 빈 문자열, 하나면 item이 배열이 아닌 객체로 온다.
 */
export function parseItems(text: string): Item[] {
  const body = text.trim();
  if (!body) throw new TagoError('빈 응답');
  let decoded: any;
  try {
    decoded = JSON.parse(body);
  } catch {
    if (/quota exceeded/i.test(body)) throw new TagoError('하루 사용 한도 초과', true);
    if (body.includes('SERVICE_KEY')) throw new TagoError('API 키 오류', true);
    if (body.includes('LIMITED_NUMBER_OF_SERVICE_REQUESTS')) throw new TagoError('하루 사용 한도 초과', true);
    throw new TagoError('응답을 읽지 못함');
  }
  const code = decoded?.OpenAPI_ServiceResponse?.cmmMsgHeader?.returnReasonCode;
  if (code !== undefined) {
    throw new TagoError(`API 오류 ${code}`, FATAL_CODES.includes(String(code)), String(code) === TOO_FAST_CODE);
  }
  const response = decoded?.response;
  if (!response) throw new TagoError('응답 형식이 다름');
  const resultCode = response.header?.resultCode;
  if (resultCode !== undefined && String(resultCode) !== '00') {
    throw new TagoError(`API 오류 ${resultCode}`, FATAL_CODES.includes(String(resultCode)), String(resultCode) === TOO_FAST_CODE);
  }
  const item = response.body?.items?.item;
  if (Array.isArray(item)) return item;
  return item && typeof item === 'object' ? [item] : [];
}

export interface FetchOptions {
  fetch: (url: string, init: { signal: AbortSignal }) => Promise<Response>;
  /**
   * 요청을 하나 보내기 직전에 부른다. 보내면 안 되면 false.
   * extra: 첫 요청이 아니라 다시 묻거나 겹쳐 묻는 것
   */
  spend: (extra: boolean) => boolean;
  /** 요청 사이를 띄우고, 너무 많이 물었다고 하면 쉬게 한다 */
  pacer?: Pacer;
  timeoutMs?: number;
  /** 답이 늦으면 같은 요청을 하나 더 보내는 시점 */
  hedgeMs?: number[];
  maxAttempts?: number;
  /** 이 시간이 지나면 새로 묻지 않는다 */
  giveUpMs?: number;
}

/**
 * TAGO는 같은 요청도 1초~10초 넘게 걸리거나 연결을 끊는다.
 * 실패하면 바로 다시 보내고, 늦으면 하나 더 보내서 먼저 온 답을 쓴다.
 */
export function fetchItems(url: string, opts: FetchOptions): Promise<Item[]> {
  const { timeoutMs = 8000, hedgeMs = [1800, 4000], maxAttempts = 4, giveUpMs = 30000 } = opts;
  const startedAt = Date.now();
  return new Promise((resolve, reject) => {
    const timers: ReturnType<typeof setTimeout>[] = [];
    const controllers = new Set<AbortController>();
    let started = 0;
    let done = false;
    let lastError = new TagoError('공공데이터 서버 연결 실패');
    const canAsk = () => started < maxAttempts && Date.now() - startedAt < giveUpMs;

    const finish = (end: () => void) => {
      if (done) return;
      done = true;
      timers.forEach(clearTimeout);
      controllers.forEach((c) => c.abort());
      end();
    };

    const attempt = async () => {
      if (done) return;
      if (!canAsk()) {
        if (controllers.size === 0) finish(() => reject(lastError));
        return;
      }
      const extra = started > 0;
      if (!opts.spend(extra)) {
        if (controllers.size === 0) finish(() => reject(extra ? lastError : new TagoError('하루 사용 한도 초과', true)));
        return;
      }
      const n = ++started;
      const controller = new AbortController();
      controllers.add(controller);
      let timeout: ReturnType<typeof setTimeout> | undefined;
      try {
        await opts.pacer?.turn();
        if (done) return;
        timeout = setTimeout(() => controller.abort(), timeoutMs);
        timers.push(timeout);
        const res = await opts.fetch(url, { signal: controller.signal });
        const items = parseItems(await res.text());
        opts.pacer?.accepted();
        finish(() => resolve(items));
      } catch (e) {
        controllers.delete(controller);
        if (e instanceof TagoError && e.tooFast) opts.pacer?.refused();
        if (done) return;
        if (e instanceof TagoError && e.fatal) finish(() => reject(e));
        else {
          // 주소에 키가 들어 있으므로 원래 오류 메시지는 밖으로 내보내지 않는다
          if (e instanceof TagoError) lastError = e;
          if (canAsk()) timers.push(setTimeout(attempt, Math.min(150 * n, 600)));
          else if (controllers.size === 0) finish(() => reject(lastError));
        }
      } finally {
        if (timeout) clearTimeout(timeout);
      }
    };

    void attempt();
    for (const ms of hedgeMs) {
      timers.push(setTimeout(() => { if (controllers.size > 0) void attempt(); }, ms));
    }
  });
}
