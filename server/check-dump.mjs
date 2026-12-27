// 임시: 정류장 목록을 로그로 꺼낸다
import { gzipSync } from 'node:zlib';
const get = async (c) => { for (let i = 0; i < 5; i++) { const r = await fetch(`${process.env.SERVER}/v1/stops?city=${c}`).catch(() => null); if (r?.ok) return (await r.json()).items; await new Promise((r) => setTimeout(r, 2000)); } throw new Error('fail'); };
const out = [];
for (const c of ['34040', '34010']) for (const s of await get(c)) out.push([c, s.nodeid, String(s.nodeno ?? ''), s.nodenm, s.gpslati, s.gpslong]);
const b = gzipSync(JSON.stringify(out)).toString('base64');
for (let i = 0; i < b.length; i += 4000) console.log('D:' + b.slice(i, i + 4000));
