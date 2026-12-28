/**
 * TAGO는 1초에 너무 많이 물으면 "API 오류 23"으로 거절한다. 거절은 답이 빨리 와서, 바로 다시 물으면
 * 점점 더 많이 묻게 되고 계속 거절당한다 (2026-12-28 11:28, 위치를 2분 넘게 하나도 못 받음).
 * 그래서 요청 사이를 띄우고, 거절당하면 모두 잠깐 쉰다.
 */
const FIRST_REST_MS = 1000;
const MAX_REST_MS = 30_000;

export class Pacer {
  private next = 0;
  private until = 0;
  private strikes = 0;
  private gapMs: number;
  private now: () => number;

  constructor(gapMs: number, now: () => number = Date.now) {
    this.gapMs = gapMs;
    this.now = now;
  }

  /** 거절당해 쉬는 중인지 */
  get resting(): boolean {
    return this.now() < this.until;
  }

  /** 물어도 될 때까지 기다린다 */
  async turn(): Promise<void> {
    for (;;) {
      const at = Math.max(this.next, this.until, this.now());
      this.next = at + this.gapMs;
      if (at > this.now()) await new Promise((done) => setTimeout(done, at - this.now()));
      if (!this.resting) return;
    }
  }

  /** 거절당했다. 이어서 거절당할수록 두 배씩 오래 쉰다. 쉬기 전에 보낸 것들의 거절은 한 번으로 센다. */
  refused(): void {
    if (this.resting) return;
    this.until = this.now() + Math.min(FIRST_REST_MS * 2 ** this.strikes, MAX_REST_MS);
    this.next = this.until;
    this.strikes++;
  }

  accepted(): void {
    if (!this.resting) this.strikes = 0;
  }
}
