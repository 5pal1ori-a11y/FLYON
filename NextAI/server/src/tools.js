// 도구 목록. 서버 도구는 여기서 실행하고, 기기 도구는 앱이 실행한다(캘린더·미리알림·기억).
// 기기 도구 중 데이터를 바꾸는 것은 앱이 사용자 승인을 받은 뒤에만 실행한다. 승인 여부 판단은
// 모델이나 서버가 아니라 앱 코드에 있다.

import { calculate, CalcError } from "./calc.js";
import { tableStats } from "./table.js";
import { readWebpage, wikipediaSearch, WebError } from "./web.js";

const fn = (name, description, properties, required = []) => ({
  type: "function",
  function: { name, description, parameters: { type: "object", properties, required } },
});

const SERVER_TOOLS = [
  fn("calculate", "수식을 정확히 계산한다. 숫자 계산은 암산하지 말고 반드시 이 도구를 쓴다. 지원: + - * / ^ 괄호, 뒤에 붙는 %(백분율), sqrt abs round(x,자리) floor ceil ln log log2 exp sin cos tan pow mod min max sum avg, 상수 pi e.",
    { expression: { type: "string", description: "예: 3200000*(1-3.3%) 또는 round(1250000/3, 0)" } }, ["expression"]),
  fn("table_stats", "첨부된 CSV·엑셀 파일의 행 수와 열별 통계(합계, 평균, 중앙값, 최솟값, 최댓값, 자주 나오는 값)를 실제로 계산한다.",
    { file_id: { type: "string", description: "첨부 파일의 id" }, sheet: { type: "string", description: "엑셀 시트 이름(생략하면 첫 시트)" } }, ["file_id"]),
  fn("wikipedia_search", "위키백과에서 주제를 검색해 문서 요약과 주소를 가져온다. 인물·개념·역사·과학 등 백과사전식 사실 확인에 쓴다.",
    { query: { type: "string" }, language: { type: "string", enum: ["ko", "en"], description: "기본 ko. 한국어 문서가 부족하면 en" } }, ["query"]),
  fn("read_webpage", "주소(URL)가 주어진 웹 페이지의 본문을 읽는다. 사용자가 준 주소나 검색 결과의 주소에만 쓴다. 주소를 지어내지 않는다.",
    { url: { type: "string", description: "https:// 로 시작하는 전체 주소" } }, ["url"]),
];

const DEVICE_TOOLS = {
  calendar: [
    fn("calendar_list_events", "사용자 기기 캘린더에서 기간 안의 일정을 읽는다.",
      { start: { type: "string", description: "시작 시각, 사용자 현지 시각 ISO 형식. 예: 2026-12-05T00:00" }, end: { type: "string", description: "끝 시각. 예: 2026-12-05T23:59" } }, ["start", "end"]),
    fn("calendar_create_event", "사용자 기기 캘린더에 일정을 추가한다. 사용자가 화면에서 승인해야 실제로 추가된다.",
      {
        title: { type: "string" }, start: { type: "string", description: "현지 시각 ISO. 예: 2026-12-05T15:00" },
        end: { type: "string", description: "현지 시각 ISO. 생략하면 시작 1시간 뒤" }, all_day: { type: "boolean" },
        location: { type: "string" }, notes: { type: "string" },
      }, ["title", "start"]),
  ],
  reminders: [
    fn("reminders_list", "사용자 기기 미리알림에서 완료하지 않은 할 일을 읽는다.", {}),
    fn("reminder_create", "사용자 기기 미리알림에 할 일을 추가한다. 사용자가 화면에서 승인해야 실제로 추가된다.",
      { title: { type: "string" }, due: { type: "string", description: "기한, 현지 시각 ISO. 없으면 생략" }, notes: { type: "string" } }, ["title"]),
  ],
  memory: [
    fn("memory_save", "사용자가 기억해 달라고 했거나 앞으로도 계속 쓰일 선호(문체, 호칭, 자주 하는 작업 방식)를 밝혔을 때, 되묻지 말고 바로 이 도구를 호출한다. 앱이 승인 화면을 띄우고, 사용자가 승인해야 저장된다. 건강·종교·정치 성향·성생활·범죄 경력 같은 민감한 정보는 사용자가 명시적으로 저장을 요청한 경우에만 쓴다.",
      { content: { type: "string", description: "한 문장으로 쓴 기억 내용. 예: 보고서는 개조식보다 서술형을 선호한다" } }, ["content"]),
  ],
};

const DEVICE_NAMES = new Set(Object.values(DEVICE_TOOLS).flat().map((t) => t.function.name));
const SERVER_NAMES = new Set(SERVER_TOOLS.map((t) => t.function.name));

export function toolsFor(capabilities, hasTable) {
  const list = SERVER_TOOLS.filter((t) => t.function.name !== "table_stats" || hasTable);
  for (const cap of ["calendar", "reminders", "memory"]) {
    if (capabilities.includes(cap)) list.push(...DEVICE_TOOLS[cap]);
  }
  return list;
}

export const isDeviceTool = (name) => DEVICE_NAMES.has(name);
export const isServerTool = (name) => SERVER_NAMES.has(name);

// 진행 화면에 보여 줄 단계 이름 (사용자용)
export function stepTitle(name, args) {
  const a = args || {};
  const cut = (s, n = 40) => { const t = String(s || "").replace(/\s+/g, " ").trim(); return t.length > n ? t.slice(0, n) + "…" : t; };
  switch (name) {
    case "calculate": return `계산: ${cut(a.expression, 48)}`;
    case "table_stats": return "표 데이터 통계 계산";
    case "wikipedia_search": return `위키백과 검색: ${cut(a.query, 30)}`;
    case "read_webpage": return `웹 페이지 읽기: ${cut(String(a.url || "").replace(/^https?:\/\//, ""), 36)}`;
    case "calendar_list_events": return "캘린더 일정 확인";
    case "calendar_create_event": return `캘린더에 일정 추가: ${cut(a.title, 24)}`;
    case "reminders_list": return "미리알림 확인";
    case "reminder_create": return `미리알림 추가: ${cut(a.title, 24)}`;
    case "memory_save": return "기억 저장 제안";
    default: return name;
  }
}

// 서버 도구 실행. 실패는 숨기지 않고 { ok:false, error } 로 모델과 사용자에게 그대로 전한다.
export async function runServerTool(name, args, context) {
  try {
    switch (name) {
      case "calculate": {
        const result = calculate(String(args.expression ?? ""));
        return { ok: true, result, detail: `= ${result.formatted}` };
      }
      case "table_stats": {
        const file = context.files.find((f) => f.id === args.file_id) || (context.tables.length === 1 ? context.tables[0] : null);
        if (!file) return { ok: false, error: `첨부 파일을 찾을 수 없습니다: ${args.file_id}` };
        const stats = tableStats(file.text, args.sheet);
        if (stats.error) return { ok: false, error: stats.error };
        if (file.truncated) stats.note = "파일이 길어 앞부분만 받았습니다. 통계는 받은 부분만의 값입니다.";
        return { ok: true, result: stats, detail: `${stats.rows.toLocaleString("en-US")}행 · ${stats.columns.length}열` };
      }
      case "wikipedia_search": {
        const found = await wikipediaSearch(args.query, args.language);
        return {
          ok: true, result: found, sources: found.results.map((r) => ({ title: `${r.title} - 위키백과`, url: r.url })),
          detail: found.results.length ? `문서 ${found.results.length}건` : "검색 결과 없음",
        };
      }
      case "read_webpage": {
        const page = await readWebpage(String(args.url ?? ""));
        return {
          ok: true, result: page, sources: [{ title: page.title, url: page.url }],
          detail: page.truncated ? "앞부분만 읽음" : "읽기 완료",
        };
      }
      default:
        return { ok: false, error: `없는 도구입니다: ${name}` };
    }
  } catch (error) {
    if (error instanceof CalcError || error instanceof WebError) return { ok: false, error: error.message };
    if (error && (error.name === "TimeoutError" || error.name === "AbortError")) return { ok: false, error: "응답 시간이 초과되었습니다" };
    return { ok: false, error: "도구를 실행하는 중 오류가 발생했습니다" };
  }
}
