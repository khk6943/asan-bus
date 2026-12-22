import text from '../../assets/privacy.txt';

const escape = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
const inline = (s: string) => escape(s).replace(/https:\/\/[^\s<]+/g, (u) => `<a href="${u}">${u}</a>`);

/** 앱과 같은 글(assets/privacy.txt)을 웹 페이지로 바꾼다. "# 제목", "## 소제목", "- 항목", 나머지는 문단. */
export function privacyHtml(source: string): string {
  let body = '';
  let inList = false;
  for (const line of source.split('\n').map((l) => l.trim()).filter(Boolean)) {
    const item = line.startsWith('- ');
    if (item !== inList) body += item ? '<ul>' : '</ul>';
    inList = item;
    if (item) body += `<li>${inline(line.slice(2))}</li>`;
    else if (line.startsWith('## ')) body += `<h2>${inline(line.slice(3))}</h2>`;
    else if (line.startsWith('# ')) body += `<h1>${inline(line.slice(2))}</h1>`;
    else body += `<p>${inline(line)}</p>`;
  }
  if (inList) body += '</ul>';
  return `<!DOCTYPE html>
<html lang="ko"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>아산·천안 버스 개인정보처리방침</title>
<style>body{max-width:680px;margin:0 auto;padding:24px 16px 48px;font:16px/1.7 sans-serif;color:#222;background:#fff;word-break:keep-all;overflow-wrap:anywhere}h1{font-size:24px;line-height:1.4}h2{font-size:18px;margin-top:32px}ul{padding-left:20px}li{margin:6px 0}a{color:#1565c0}</style>
</head><body>${body}</body></html>`;
}

/** 운영자 이름과 메일을 아직 안 적었으면 공개하지 않는다. */
export const isDraft = (source: string) => source.includes('(출시 전에 적을 예정)');

export function privacyPage(): Response {
  if (isDraft(text)) return new Response('준비 중이에요', { status: 404, headers: { 'content-type': 'text/plain; charset=utf-8' } });
  return new Response(privacyHtml(text), { headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'public, max-age=300' } });
}
