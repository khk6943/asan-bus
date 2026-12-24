// 서울에서 실행되는 Cloudflare로 아산시·천안시 버스 사이트에 접속되는지 확인하는 임시 서버 (시험 뒤 지움)
import { DurableObject } from 'cloudflare:workers';
const one = async (name, url, init) => {
  const t = Date.now();
  try {
    const r = await fetch(url, { ...init, signal: AbortSignal.timeout(10000) });
    const body = await r.text();
    const head = name === 'trace' ? body.match(/colo=\w+|loc=\w+/g)?.join(' ') : body.slice(0, 80).replace(/\s+/g, ' ');
    return { name, status: r.status, ms: Date.now() - t, len: body.length, head };
  } catch (e) { return { name, ms: Date.now() - t, error: String(e) }; }
};
const probe = () => Promise.all([
  one('trace', 'https://www.cloudflare.com/cdn-cgi/trace'),
  one('asan', 'https://bus.asan.go.kr/web/main'),
  one('cheonan', 'https://its.cheonan.go.kr/bis/busStop.do'),
]);
export class Probe extends DurableObject { probe() { return probe(); } }
export default {
  async fetch(req, env) {
    if (new URL(req.url).pathname !== `/${env.PATH_KEY}`) return new Response('', { status: 404 });
    const [worker, hub] = await Promise.all([probe(), env.P.get(env.P.idFromName('hub')).probe()]);
    return Response.json({ worker, hub });
  },
};
