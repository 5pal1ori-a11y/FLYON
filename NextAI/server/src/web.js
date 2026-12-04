// 웹 도구: 위키백과 검색(공식 MediaWiki API), 웹 페이지 읽기.
// 일반 웹 검색 API 는 아직 연결하지 않았다. (키가 필요한 유료 API. README 참조)

const USER_AGENT = "NextAI/0.1 (iOS assistant app; server-side fetch)";

export class WebError extends Error {}

// 내부망·로컬 주소로의 요청을 막는다.
export function assertPublicUrl(raw) {
  let url;
  try { url = new URL(raw); } catch { throw new WebError("주소 형식이 올바르지 않습니다"); }
  if (url.protocol !== "https:" && url.protocol !== "http:") throw new WebError("http/https 주소만 읽을 수 있습니다");
  if (url.username || url.password) throw new WebError("계정 정보가 들어 있는 주소는 읽지 않습니다");
  if (url.port && !["80", "443"].includes(url.port)) throw new WebError("기본 포트의 주소만 읽을 수 있습니다");
  const host = url.hostname.toLowerCase().replace(/^\[|\]$/g, "");
  if (!host.includes(".") || host.includes(":")) throw new WebError("공개 웹 주소만 읽을 수 있습니다");
  if (/^[0-9.]+$/.test(host) || /^0x/i.test(host)) throw new WebError("IP 주소는 읽지 않습니다");
  if (/(^|\.)(localhost|local|internal|lan|home|corp|intranet|test|invalid|example)$/.test(host)) throw new WebError("공개 웹 주소만 읽을 수 있습니다");
  return url;
}

const ENTITIES = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " ", middot: "·", hellip: "…", ndash: "–", mdash: "—", lsquo: "‘", rsquo: "’", ldquo: "“", rdquo: "”", copy: "©" };

export function decodeEntities(text) {
  return text.replace(/&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);/g, (whole, body) => {
    try {
      if (body[0] === "#") return String.fromCodePoint(body[1] === "x" || body[1] === "X" ? parseInt(body.slice(2), 16) : parseInt(body.slice(1), 10));
    } catch { return ""; }
    return body in ENTITIES ? ENTITIES[body] : whole;
  });
}

export function htmlToText(html) {
  const title = decodeEntities(((html.match(/<title[^>]*>([\s\S]*?)<\/title>/i) || [])[1] || "").replace(/\s+/g, " ").trim());
  let body = html
    .replace(/<!--[\s\S]*?-->/g, " ")
    .replace(/<(script|style|noscript|svg|template|iframe|head|nav|footer|form)\b[\s\S]*?<\/\1\s*>/gi, " ")
    .replace(/<(br|hr)\b[^>]*>/gi, "\n")
    .replace(/<\/(p|div|section|article|li|tr|h[1-6]|blockquote|pre|table|ul|ol|dd|dt)\s*>/gi, "\n")
    .replace(/<(li)\b[^>]*>/gi, "- ")
    .replace(/<\/(td|th)\s*>/gi, " | ")
    .replace(/<[^>]+>/g, " ");
  body = decodeEntities(body)
    .replace(/[ \t ]+/g, " ")
    .split("\n").map((l) => l.trim()).filter((l, i, all) => l !== "" || (i > 0 && all[i - 1] !== ""))
    .join("\n").replace(/\n{3,}/g, "\n\n").trim();
  return { title, text: body };
}

async function fetchLimited(url, { timeoutMs = 10000, maxBytes = 1500000, accept } = {}) {
  let current = assertPublicUrl(url);
  for (let hop = 0; hop < 4; hop++) {
    const res = await fetch(current.toString(), {
      redirect: "manual",
      headers: { "user-agent": USER_AGENT, accept: accept || "text/html,text/plain;q=0.9,*/*;q=0.1", "accept-language": "ko,en;q=0.8" },
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (res.status >= 300 && res.status < 400) {
      const location = res.headers.get("location");
      if (!location) throw new WebError(`리다이렉트 주소가 없습니다 (HTTP ${res.status})`);
      current = assertPublicUrl(new URL(location, current).toString());
      continue;
    }
    if (!res.ok) throw new WebError(`페이지가 HTTP ${res.status} 로 응답했습니다`);
    const type = (res.headers.get("content-type") || "").toLowerCase();
    const reader = res.body.getReader();
    const chunks = [];
    let total = 0;
    let truncated = false;
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.length;
      chunks.push(value);
      if (total >= maxBytes) { truncated = true; await reader.cancel(); break; }
    }
    const bytes = new Uint8Array(total);
    let p = 0;
    for (const c of chunks) { bytes.set(c, p); p += c.length; }
    const charset = (type.match(/charset=([\w-]+)/) || [])[1] || "utf-8";
    let text;
    try { text = new TextDecoder(charset).decode(bytes); } catch { text = new TextDecoder().decode(bytes); }
    return { finalUrl: current.toString(), type, text, truncated };
  }
  throw new WebError("리다이렉트가 너무 많습니다");
}

export async function readWebpage(rawUrl, maxChars = 12000) {
  const page = await fetchLimited(rawUrl);
  if (!/text\/html|text\/plain|application\/xhtml|application\/json|text\/markdown/.test(page.type)) {
    throw new WebError(`글자로 읽을 수 없는 형식입니다 (${page.type || "형식 미상"})`);
  }
  const parsed = page.type.includes("html") ? htmlToText(page.text) : { title: "", text: page.text.trim() };
  if (parsed.text.length < 80) throw new WebError("페이지에서 읽을 수 있는 본문이 거의 없습니다 (스크립트로 그려지는 페이지일 수 있습니다)");
  return {
    url: page.finalUrl, title: parsed.title || page.finalUrl,
    text: parsed.text.slice(0, maxChars),
    truncated: page.truncated || parsed.text.length > maxChars,
  };
}

export async function wikipediaSearch(query, lang = "ko") {
  const language = lang === "en" ? "en" : "ko";
  const q = String(query || "").trim().slice(0, 200);
  if (!q) throw new WebError("검색어가 비어 있습니다");
  const base = `https://${language}.wikipedia.org/w/api.php`;
  const search = new URL(base);
  search.search = new URLSearchParams({ action: "query", list: "search", srsearch: q, srlimit: "4", format: "json", utf8: "1" }).toString();
  const sres = await fetch(search, { headers: { "user-agent": USER_AGENT }, signal: AbortSignal.timeout(10000) });
  if (!sres.ok) throw new WebError(`위키백과가 HTTP ${sres.status} 로 응답했습니다`);
  const hits = ((await sres.json()).query || {}).search || [];
  if (hits.length === 0) return { language, results: [] };

  const extract = new URL(base);
  extract.search = new URLSearchParams({
    // exintro 가 없으면 MediaWiki 는 한 번에 문서 하나의 본문만 돌려준다.
    action: "query", prop: "extracts", explaintext: "1", exintro: "1", exlimit: String(hits.length),
    pageids: hits.map((h) => h.pageid).join("|"), format: "json", utf8: "1",
  }).toString();
  const eres = await fetch(extract, { headers: { "user-agent": USER_AGENT }, signal: AbortSignal.timeout(10000) });
  if (!eres.ok) throw new WebError(`위키백과가 HTTP ${eres.status} 로 응답했습니다`);
  const pages = ((await eres.json()).query || {}).pages || {};
  return {
    language,
    results: hits.map((h) => ({
      title: h.title,
      url: `https://${language}.wikipedia.org/wiki/${encodeURIComponent(h.title.replace(/ /g, "_"))}`,
      text: ((pages[h.pageid] || {}).extract || "").trim().slice(0, 2500),
    })).filter((r) => r.text),
  };
}
