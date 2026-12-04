// 표(CSV) 통계. 합계·평균 같은 값은 모델이 어림하지 않고 여기서 실제로 계산한다.

export function parseCsv(text, maxRows = 20000) {
  const rows = [];
  let row = [];
  let cell = "";
  let quoted = false;
  const delimiter = detectDelimiter(text);
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quoted) {
      if (c === '"') {
        if (text[i + 1] === '"') { cell += '"'; i++; } else quoted = false;
      } else cell += c;
      continue;
    }
    if (c === '"' && cell === "") { quoted = true; continue; }
    if (c === delimiter) { row.push(cell); cell = ""; continue; }
    if (c === "\n" || c === "\r") {
      if (c === "\r" && text[i + 1] === "\n") i++;
      row.push(cell); cell = "";
      if (row.some((x) => x.trim() !== "")) rows.push(row);
      row = [];
      if (rows.length >= maxRows) return { rows, truncated: true };
      continue;
    }
    cell += c;
  }
  row.push(cell);
  if (row.some((x) => x.trim() !== "")) rows.push(row);
  return { rows, truncated: false };
}

function detectDelimiter(text) {
  const first = text.split(/\r?\n/, 1)[0] || "";
  const counts = { ",": 0, "\t": 0, ";": 0 };
  let quoted = false;
  for (const c of first) {
    if (c === '"') quoted = !quoted;
    else if (!quoted && c in counts) counts[c]++;
  }
  return Object.entries(counts).sort((a, b) => b[1] - a[1])[0][1] > 0
    ? Object.entries(counts).sort((a, b) => b[1] - a[1])[0][0]
    : ",";
}

export function toNumber(raw) {
  if (typeof raw !== "string") return null;
  let s = raw.trim();
  if (!s) return null;
  let percent = false;
  if (s.endsWith("%")) { percent = true; s = s.slice(0, -1); }
  s = s.replace(/^[₩$€¥]/, "").replace(/원$/, "").trim();
  if (/^\(.*\)$/.test(s)) s = "-" + s.slice(1, -1);
  if (!/^[-+]?(\d{1,3}(,\d{3})+|\d+)?(\.\d+)?([eE][-+]?\d+)?$/.test(s) || !/\d/.test(s)) return null;
  const n = parseFloat(s.replace(/,/g, ""));
  if (!Number.isFinite(n)) return null;
  return percent ? n / 100 : n;
}

function clean(n) {
  return Number(n.toPrecision(12));
}

// 시트가 여러 개인 XLSX 추출 결과("[시트: 이름]" 구분)도 받는다.
export function splitSheets(text) {
  const parts = text.split(/^\[시트: (.*)\]$/m);
  if (parts.length < 3) return [{ name: null, csv: text }];
  const sheets = [];
  for (let i = 1; i < parts.length; i += 2) sheets.push({ name: parts[i], csv: parts[i + 1].trim() });
  return sheets;
}

export function tableStats(text, sheetName) {
  const sheets = splitSheets(text);
  const sheet = sheetName ? sheets.find((s) => s.name === sheetName) : sheets[0];
  if (!sheet) return { error: `시트를 찾을 수 없습니다: ${sheetName}`, sheets: sheets.map((s) => s.name) };
  const { rows, truncated } = parseCsv(sheet.csv);
  if (rows.length === 0) return { error: "표에 데이터가 없습니다" };

  const width = Math.max(...rows.map((r) => r.length));
  const firstNumeric = rows[0].filter((c) => toNumber(c) !== null).length;
  const hasHeader = rows.length > 1 && firstNumeric === 0;
  const header = hasHeader ? rows[0] : null;
  const data = hasHeader ? rows.slice(1) : rows;

  const columns = [];
  for (let c = 0; c < width && c < 60; c++) {
    const name = header && header[c] && header[c].trim() ? header[c].trim() : `열${c + 1}`;
    const values = [];
    let filled = 0;
    for (const r of data) {
      const raw = r[c];
      if (raw === undefined || raw.trim() === "") continue;
      filled++;
      const n = toNumber(raw);
      if (n !== null) values.push(n);
    }
    if (filled > 0 && values.length >= filled * 0.8) {
      const sorted = [...values].sort((a, b) => a - b);
      const sum = values.reduce((s, x) => s + x, 0);
      const mid = sorted.length >> 1;
      const median = sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
      columns.push({
        name, type: "number", count: values.length, non_numeric: filled - values.length,
        sum: clean(sum), mean: clean(sum / values.length), median: clean(median),
        min: sorted[0], max: sorted[sorted.length - 1],
      });
    } else {
      const seen = new Map();
      for (const r of data) {
        const raw = (r[c] || "").trim();
        if (raw) seen.set(raw, (seen.get(raw) || 0) + 1);
      }
      const top = [...seen.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5).map(([value, count]) => ({ value: value.slice(0, 60), count }));
      columns.push({ name, type: "text", count: filled, distinct: seen.size, top });
    }
  }
  return {
    sheet: sheet.name, sheets: sheets.length > 1 ? sheets.map((s) => s.name) : undefined,
    rows: data.length, has_header: hasHeader, truncated, columns,
  };
}
