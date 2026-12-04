import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { calculate, evaluate, CalcError } from "../src/calc.js";
import { tableStats, parseCsv, toNumber } from "../src/table.js";
import { extractDocument, ExtractError } from "../src/extract.js";
import { htmlToText, assertPublicUrl, WebError } from "../src/web.js";
import { normalize, parseJson } from "../src/provider.js";

test("calc: 기본 연산과 우선순위", () => {
  assert.equal(evaluate("1+2*3"), 7);
  assert.equal(evaluate("(1+2)*3"), 9);
  assert.equal(evaluate("2^3^2"), 512);
  assert.equal(evaluate("-2^2"), -4);
  assert.equal(evaluate("2**10"), 1024);
  assert.equal(evaluate("10 ÷ 4 × 2"), 5);
});
test("calc: 백분율, 쉼표, 함수", () => {
  assert.equal(calculate("3200000*(1-3.3%)").value, 3094400);
  assert.equal(calculate("3,200,000 * 12").formatted, "38,400,000");
  assert.equal(calculate("round(1250000/3, 0)").value, 416667);
  assert.equal(calculate("round(2.345, 2)").value, 2.35);
  assert.equal(calculate("max(1, 5, 3) + sqrt(16)").value, 9);
  assert.equal(calculate("0.1+0.2").formatted, "0.3");
  assert.equal(calculate("avg(10,20,30)").value, 20);
  assert.equal(calculate("1.5e3 + 1").value, 1501);
  assert.equal(calculate("-1234567.891").formatted, "-1,234,567.891");
});
test("calc: 오류는 숨기지 않는다", () => {
  for (const bad of ["1/0", "2+", "foo(1)", "1 2", "a", "", "process.exit()", "1;2", "((1)", "round()", "10^10000"]) {
    assert.throws(() => evaluate(bad), CalcError, bad);
  }
});

test("table: 숫자 해석", () => {
  assert.equal(toNumber("1,200,000"), 1200000);
  assert.equal(toNumber("₩3,000원"), 3000);
  assert.equal(toNumber("12.5%"), 0.125);
  assert.equal(toNumber("(500)"), -500);
  assert.equal(toNumber("서울"), null);
  assert.equal(toNumber("2026-12-04"), null);
});
test("table: 통계", () => {
  const csv = '월,매출,지역\n1,"1,200,000",서울\n2,1500000,부산\n3,900000,서울\n';
  const s = tableStats(csv);
  assert.equal(s.rows, 3);
  assert.equal(s.has_header, true);
  const sales = s.columns.find((c) => c.name === "매출");
  assert.deepEqual([sales.sum, sales.mean, sales.median, sales.min, sales.max], [3600000, 1200000, 1200000, 900000, 1500000]);
  const region = s.columns.find((c) => c.name === "지역");
  assert.equal(region.type, "text");
  assert.deepEqual(region.top[0], { value: "서울", count: 2 });
});
test("table: 따옴표·탭 구분", () => {
  assert.deepEqual(parseCsv('a,"b ""c"", d"\n1,2').rows, [["a", 'b "c", d'], ["1", "2"]]);
  assert.equal(tableStats("이름\t점수\n가\t10\n나\t20").columns[1].sum, 30);
});

test("extract: DOCX 본문과 표", async () => {
  const doc = await extractDocument(new Uint8Array(readFileSync("test/fixtures/sample.docx")), "sample.docx");
  assert.equal(doc.kind, "docx");
  assert.match(doc.text, /분기 보고서/);
  assert.match(doc.text, /R&D & 마케팅 <확대>/);
  assert.match(doc.text, /\| 서버 \| 1,200,000 \| 월 \|/);
});
test("extract: XLSX 시트와 통계 연결", async () => {
  const doc = await extractDocument(new Uint8Array(readFileSync("test/fixtures/sample.xlsx")), "sample.xlsx");
  assert.equal(doc.kind, "xlsx");
  assert.deepEqual(doc.sheets, ["매출", "메모"]);
  assert.match(doc.text, /"대구, 경북"/);
  assert.match(doc.text, /"견적 ""A""",TRUE/);
  const s = tableStats(doc.text, "매출");
  assert.equal(s.rows, 4);
  assert.equal(s.columns.find((c) => c.name === "매출").sum, 3600000.5);
  assert.equal(tableStats(doc.text, "메모").rows, 1);
  assert.ok(tableStats(doc.text, "없는시트").error);
});
test("extract: ZIP 이 아니면 거절", async () => {
  await assert.rejects(() => extractDocument(new Uint8Array(100), "a.docx"), ExtractError);
});

test("web: HTML 에서 본문만", () => {
  const { title, text } = htmlToText("<html><head><title>제목 &amp; 부제</title><style>p{}</style></head><body><script>alert(1)</script><nav>메뉴</nav><h1>머리</h1><p>첫 문단&nbsp;입니다.</p><ul><li>하나</li><li>둘</li></ul></body></html>");
  assert.equal(title, "제목 & 부제");
  assert.equal(text, "머리\n첫 문단 입니다.\n- 하나\n- 둘");
});
test("web: 내부 주소 차단", () => {
  for (const bad of ["http://localhost/a", "http://127.0.0.1/", "http://192.168.0.1/", "ftp://example.org/", "https://user:pw@naver.com/", "http://[::1]/", "https://intranet/", "https://a.internal/x", "https://naver.com:8443/", "file:///etc/passwd", "not a url"]) {
    assert.throws(() => assertPublicUrl(bad), WebError, bad);
  }
  assert.equal(assertPublicUrl("https://ko.wikipedia.org/wiki/서울").hostname, "ko.wikipedia.org");
});

test("provider: 응답 형식 정리, 내부 추론은 버린다", () => {
  const out = normalize({ choices: [{ finish_reason: "tool_calls", message: { content: null, reasoning: "비공개", tool_calls: [{ id: "x", type: "function", function: { name: "calculate", arguments: '{"expression":"1+1"}' } }] } }] }, "m");
  assert.equal(out.text, "");
  assert.equal(out.toolCalls[0].name, "calculate");
  assert.deepEqual(out.toolCalls[0].arguments, { expression: "1+1" });
  assert.match(out.toolCalls[0].id, /^[a-zA-Z0-9]{9}$/);
  assert.ok(!JSON.stringify(out).includes("비공개"));
  assert.equal(normalize({ response: "안녕" }, "m").text, "안녕");
  assert.equal(normalize({ choices: [{ message: { tool_calls: [{ function: { name: "a", arguments: "{bad" } }] } }] }, "m").toolCalls[0].invalid, true);
  assert.deepEqual(parseJson('앞 {"a":1} 뒤'), { a: 1 });
});
