// 우리 서버와 같은 위치 설정으로 아산시 버스 사이트에 접속되는지만 확인한다 (배포하지 않음)
const one = async (name, url, init) => {
  const t = Date.now();
  try {
    const r = await fetch(url, { ...init, signal: AbortSignal.timeout(15000) });
    const body = await r.text();
    return { name, status: r.status, ms: Date.now() - t, head: body.slice(0, name === 'trace' ? 400 : 120) };
  } catch (e) { return { name, ms: Date.now() - t, error: String(e) }; }
};
export default {
  async fetch(req) {
    const out = [{ colo: req.cf?.colo }];
    out.push(await one('trace', 'https://www.cloudflare.com/cdn-cgi/trace'));
    for (let i = 0; i < 3; i++) out.push(await one('asan', 'https://bus.asan.go.kr/web/main'));
    out.push(await one('cheonan', 'https://its.cheonan.go.kr/bis/busStop.do'));
    return Response.json(out);
  },
};
