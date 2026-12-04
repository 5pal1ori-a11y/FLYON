// DOCX / XLSX 에서 글자를 꺼낸다. (iOS 에는 이 형식을 읽는 기본 API 가 없어 서버에서 처리한다.)
// 두 형식 모두 ZIP 안의 XML 이다. 외부 라이브러리 없이 ZIP 을 직접 읽는다.
// 파일은 저장하지 않고, 요청을 처리하는 동안 메모리에서만 다룬다.

export class ExtractError extends Error {}

const MAX_ENTRY_BYTES = 30 * 1024 * 1024; // 압축을 푼 XML 하나의 상한 (압축 폭탄 방지)
const MAX_TOTAL_BYTES = 60 * 1024 * 1024;

function readZipDirectory(bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let eocd = -1;
  for (let i = bytes.length - 22; i >= Math.max(0, bytes.length - 65557); i--) {
    if (view.getUint32(i, true) === 0x06054b50) { eocd = i; break; }
  }
  if (eocd < 0) throw new ExtractError("ZIP 형식이 아닙니다");
  const count = view.getUint16(eocd + 10, true);
  let offset = view.getUint32(eocd + 16, true);
  const entries = new Map();
  const decoder = new TextDecoder();
  for (let n = 0; n < count; n++) {
    if (offset + 46 > bytes.length || view.getUint32(offset, true) !== 0x02014b50) throw new ExtractError("ZIP 목록이 손상되었습니다");
    const method = view.getUint16(offset + 10, true);
    const compressedSize = view.getUint32(offset + 20, true);
    const size = view.getUint32(offset + 24, true);
    const nameLen = view.getUint16(offset + 28, true);
    const extraLen = view.getUint16(offset + 30, true);
    const commentLen = view.getUint16(offset + 32, true);
    const localOffset = view.getUint32(offset + 42, true);
    const name = decoder.decode(bytes.subarray(offset + 46, offset + 46 + nameLen));
    entries.set(name, { method, compressedSize, size, localOffset });
    offset += 46 + nameLen + extraLen + commentLen;
  }
  return { view, entries };
}

async function readEntry(bytes, zip, name, budget) {
  const entry = zip.entries.get(name);
  if (!entry) return null;
  if (entry.size > MAX_ENTRY_BYTES) throw new ExtractError("문서가 너무 큽니다");
  budget.used += entry.size;
  if (budget.used > MAX_TOTAL_BYTES) throw new ExtractError("문서가 너무 큽니다");
  const at = entry.localOffset;
  if (zip.view.getUint32(at, true) !== 0x04034b50) throw new ExtractError("ZIP 항목이 손상되었습니다");
  const start = at + 30 + zip.view.getUint16(at + 26, true) + zip.view.getUint16(at + 28, true);
  const data = bytes.subarray(start, start + entry.compressedSize);
  if (entry.method === 0) return new TextDecoder().decode(data);
  if (entry.method !== 8) throw new ExtractError("지원하지 않는 압축 방식입니다");
  const stream = new Blob([data]).stream().pipeThrough(new DecompressionStream("deflate-raw"));
  const reader = stream.getReader();
  const chunks = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > MAX_ENTRY_BYTES) { await reader.cancel(); throw new ExtractError("문서가 너무 큽니다"); }
    chunks.push(value);
  }
  const out = new Uint8Array(total);
  let p = 0;
  for (const c of chunks) { out.set(c, p); p += c.length; }
  return new TextDecoder().decode(out);
}

export function decodeXml(text) {
  return text
    .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'")
    .replace(/&#x([0-9a-fA-F]+);/g, (_, h) => safeCodePoint(parseInt(h, 16)))
    .replace(/&#(\d+);/g, (_, d) => safeCodePoint(parseInt(d, 10)))
    .replace(/&amp;/g, "&");
}
function safeCodePoint(n) {
  try { return String.fromCodePoint(n); } catch { return ""; }
}

// ---- DOCX ----

function docxParagraph(xml) {
  let out = "";
  const re = /<w:t(?:\s[^>]*)?>([\s\S]*?)<\/w:t>|<w:tab\b[^>]*\/>|<w:br\b[^>]*\/>|<w:cr\b[^>]*\/>/g;
  let m;
  while ((m = re.exec(xml))) {
    if (m[1] !== undefined) out += decodeXml(m[1]);
    else if (m[0].startsWith("<w:tab")) out += "\t";
    else out += "\n";
  }
  return out;
}

function docxBody(xml) {
  const lines = [];
  // 표는 행마다 한 줄, 칸은 " | " 로 구분한다. 표 밖 문단은 한 줄씩.
  const re = /<w:tbl\b[\s\S]*?<\/w:tbl>|<w:p\b[\s\S]*?<\/w:p>/g;
  let m;
  while ((m = re.exec(xml))) {
    const block = m[0];
    if (block.startsWith("<w:tbl")) {
      const rows = block.match(/<w:tr\b[\s\S]*?<\/w:tr>/g) || [];
      for (const row of rows) {
        const cells = (row.match(/<w:tc\b[\s\S]*?<\/w:tc>/g) || []).map((cell) =>
          (cell.match(/<w:p\b[\s\S]*?<\/w:p>/g) || []).map(docxParagraph).filter(Boolean).join(" ").trim());
        lines.push("| " + cells.join(" | ") + " |");
      }
      lines.push("");
    } else {
      lines.push(docxParagraph(block));
    }
  }
  return lines.join("\n").replace(/\n{3,}/g, "\n\n").trim();
}

// ---- XLSX ----

function columnIndex(ref) {
  let n = 0;
  for (const ch of ref) {
    if (ch < "A" || ch > "Z") break;
    n = n * 26 + (ch.charCodeAt(0) - 64);
  }
  return n - 1;
}

function csvCell(value) {
  return /[",\n]/.test(value) ? '"' + value.replace(/"/g, '""') + '"' : value;
}

function sheetToCsv(xml, shared, maxRows) {
  const rows = xml.match(/<row\b[\s\S]*?<\/row>/g) || [];
  const lines = [];
  let truncated = false;
  for (const row of rows) {
    if (lines.length >= maxRows) { truncated = true; break; }
    const cells = [];
    const re = /<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g;
    let m;
    while ((m = re.exec(row))) {
      const attrs = m[1];
      const inner = m[2] || "";
      const ref = (attrs.match(/\br="([A-Z]+)\d+"/) || [])[1];
      const type = (attrs.match(/\bt="(\w+)"/) || [])[1];
      const col = ref ? columnIndex(ref) : cells.length;
      if (col > 200) continue;
      let value = "";
      if (type === "inlineStr") {
        value = (inner.match(/<t(?:\s[^>]*)?>([\s\S]*?)<\/t>/g) || []).map((t) => decodeXml(t.replace(/<[^>]+>/g, ""))).join("");
      } else {
        const v = (inner.match(/<v>([\s\S]*?)<\/v>/) || [])[1];
        if (v !== undefined) {
          if (type === "s") value = shared[parseInt(v, 10)] ?? "";
          else if (type === "b") value = v === "1" ? "TRUE" : "FALSE";
          else value = decodeXml(v);
        }
      }
      while (cells.length < col) cells.push("");
      cells[col] = value;
    }
    if (cells.some((c) => c !== "")) lines.push(cells.map(csvCell).join(","));
  }
  return { csv: lines.join("\n"), truncated };
}

export async function extractDocument(bytes, fileName) {
  const lower = String(fileName || "").toLowerCase();
  const zip = readZipDirectory(bytes);
  const budget = { used: 0 };

  if (zip.entries.has("word/document.xml") || lower.endsWith(".docx")) {
    const xml = await readEntry(bytes, zip, "word/document.xml", budget);
    if (xml === null) throw new ExtractError("DOCX 본문을 찾을 수 없습니다");
    return { kind: "docx", text: docxBody(xml), sheets: null, truncated: false };
  }

  if (zip.entries.has("xl/workbook.xml") || lower.endsWith(".xlsx")) {
    const workbook = await readEntry(bytes, zip, "xl/workbook.xml", budget);
    if (workbook === null) throw new ExtractError("XLSX 통합 문서를 찾을 수 없습니다");
    const sharedXml = (await readEntry(bytes, zip, "xl/sharedStrings.xml", budget)) || "";
    const shared = (sharedXml.match(/<si\b[\s\S]*?<\/si>|<si\/>/g) || []).map((si) =>
      (si.match(/<t(?:\s[^>]*)?>([\s\S]*?)<\/t>/g) || []).map((t) => decodeXml(t.replace(/<[^>]+>/g, ""))).join(""));
    const rels = (await readEntry(bytes, zip, "xl/_rels/workbook.xml.rels", budget)) || "";
    const targets = new Map();
    for (const rel of rels.match(/<Relationship\b[^>]*>/g) || []) {
      const id = (rel.match(/\bId="([^"]+)"/) || [])[1];
      const target = (rel.match(/\bTarget="([^"]+)"/) || [])[1];
      if (id && target) targets.set(id, target.startsWith("/") ? target.slice(1) : "xl/" + target);
    }
    const sheets = [];
    let truncated = false;
    let index = 0;
    for (const tag of workbook.match(/<sheet\b[^>]*>/g) || []) {
      index++;
      if (sheets.length >= 10) { truncated = true; break; }
      const name = decodeXml((tag.match(/\bname="([^"]*)"/) || [])[1] || `Sheet${index}`);
      const rid = (tag.match(/\br:id="([^"]+)"/) || [])[1];
      const path = targets.get(rid) || `xl/worksheets/sheet${index}.xml`;
      const xml = await readEntry(bytes, zip, path, budget);
      if (xml === null) continue;
      const sheet = sheetToCsv(xml, shared, 2000);
      truncated = truncated || sheet.truncated;
      sheets.push({ name, csv: sheet.csv });
    }
    const text = sheets.map((s) => `[시트: ${s.name}]\n${s.csv}`).join("\n\n");
    return { kind: "xlsx", text, sheets: sheets.map((s) => s.name), truncated };
  }

  throw new ExtractError("DOCX 또는 XLSX 파일만 지원합니다");
}
