import test from "node:test";
import assert from "node:assert/strict";
import { runAgent, sanitizeRequest, systemPrompt, LIMITS } from "../src/agent.js";

const DEVICE = "0f8fad5b-d9cb-469f-a165-70867728950e";

// 정해진 응답을 차례로 돌려주는 가짜 모델
function scripted(replies) {
  const calls = [];
  let n = 0;
  return {
    calls,
    async chat(input) {
      calls.push(input);
      const next = replies[n++];
      if (!next) throw new Error("응답이 더 없습니다");
      if (next instanceof Error) throw next;
      return { text: next.text || "", toolCalls: (next.tools || []).map((t, i) => ({ id: `call${n}x${i}`, name: t[0], arguments: t[1] })), truncated: false, model: "fake" };
    },
  };
}
const collect = () => { const events = []; return { events, emit: (e, d) => events.push([e, d]) }; };
const base = (extra = {}) => ({ device_id: DEVICE, messages: [{ role: "user", content: "320만원에서 3.3% 떼면?" }], ...extra });

test("채팅: 계획만 세우고 바로 답한다 (검증 생략)", async () => {
  const provider = scripted([{ text: '{"mode":"chat","title":"인사","steps":[]}' }, { text: "안녕하세요." }]);
  const { events, emit } = collect();
  const r = await runAgent({ provider, body: base({ messages: [{ role: "user", content: "안녕" }] }), emit });
  assert.equal(r.status, "completed");
  assert.deepEqual(events.map((e) => e[0]), ["plan", "answer"]);
  assert.equal(events[1][1].verification.status, "skipped");
});

test("작업: 계산 도구를 실제로 실행하고 검증을 거친다", async () => {
  const provider = scripted([
    { text: '{"mode":"task","title":"실수령액 계산","steps":["공제액 계산","결과 정리"]}' },
    { tools: [["calculate", { expression: "3200000*(1-3.3%)" }]] },
    { text: "3,094,400원이 남습니다." },
    { text: '{"ok":true,"issues":[]}' },
  ]);
  const { events, emit } = collect();
  const r = await runAgent({ provider, body: base(), emit });
  assert.equal(r.status, "completed");
  const steps = events.filter((e) => e[0] === "step").map((e) => [e[1].tool, e[1].status, e[1].detail]);
  assert.deepEqual(steps, [["calculate", "running", undefined], ["calculate", "done", "= 3,094,400"], ["verify", "running", undefined], ["verify", "done", "근거와 대조 완료"]]);
  const toolMessage = provider.calls[2].messages.find((m) => m.role === "tool");
  assert.match(toolMessage.content, /3094400/);
  assert.equal(events.at(-1)[1].verification.status, "passed");
});

test("검증에서 문제가 나오면 고쳐 쓰고 그 사실을 알린다", async () => {
  const provider = scripted([
    { text: '{"mode":"task","title":"계산","steps":["계산"]}' },
    { tools: [["calculate", { expression: "2+2" }]] },
    { text: "답은 5입니다." },
    { text: '{"ok":false,"issues":["계산 결과는 4인데 5라고 썼습니다."]}' },
    { text: "답은 4입니다." },
  ]);
  const { events, emit } = collect();
  await runAgent({ provider, body: base(), emit });
  const answer = events.at(-1)[1];
  assert.equal(answer.text, "답은 4입니다.");
  assert.equal(answer.verification.status, "corrected");
  assert.equal(answer.verification.notes.length, 1);
});

test("도구 실패는 실패로 보고된다", async () => {
  const provider = scripted([
    { text: '{"mode":"task","title":"계산","steps":["계산"]}' },
    { tools: [["calculate", { expression: "1/0" }], ["nope", {}]] },
    { text: "0으로 나눌 수 없어 계산하지 못했습니다." },
    { text: '{"ok":true,"issues":[]}' },
  ]);
  const { events, emit } = collect();
  await runAgent({ provider, body: base(), emit });
  const failed = events.filter((e) => e[0] === "step" && e[1].status === "failed");
  assert.equal(failed.length, 2);
  assert.equal(failed[0][1].detail, "0으로 나눌 수 없습니다");
  assert.equal(events.at(-1)[1].failures, 2);
});

test("기기 도구: 상태를 돌려주고 멈춘 뒤, 결과를 받아 이어 간다", async () => {
  const provider = scripted([
    { text: '{"mode":"task","title":"일정 추가","steps":["일정 추가"]}' },
    { tools: [["calendar_create_event", { title: "치과", start: "2026-12-05T15:00" }]] },
  ]);
  const first = collect();
  const body = base({ messages: [{ role: "user", content: "내일 3시 치과 일정 넣어줘" }], capabilities: ["calendar"] });
  const r1 = await runAgent({ provider, body, emit: first.emit });
  assert.equal(r1.status, "awaiting_device");
  const pending = first.events.at(-1);
  assert.equal(pending[0], "device_tools");
  assert.equal(pending[1].calls[0].name, "calendar_create_event");
  assert.ok(!first.events.some((e) => e[0] === "answer"));

  // 사용자가 거부한 경우: 모델에게 실행되지 않았다고 전달된다
  const provider2 = scripted([{ text: "승인하지 않으셔서 일정을 추가하지 않았습니다." }, { text: '{"ok":true,"issues":[]}' }]);
  const second = collect();
  const state = JSON.parse(JSON.stringify(pending[1].state));
  const r2 = await runAgent({ provider: provider2, emit: second.emit, body: { ...body, resume: { state, tool_results: [{ id: pending[1].calls[0].id, status: "rejected", content: "" }] } } });
  assert.equal(r2.status, "completed");
  const toolMessage = provider2.calls[0].messages.at(-1);
  assert.equal(toolMessage.role, "tool");
  assert.match(toolMessage.content, /승인하지 않았다/);
  assert.ok(!second.events.some((e) => e[0] === "plan"));
  assert.equal(second.events.at(-1)[1].failures, 1);
});

test("권한을 켜지 않은 기기 도구는 쓸 수 없다", async () => {
  const provider = scripted([
    { text: '{"mode":"task","title":"일정","steps":["일정"]}' },
    { tools: [["calendar_create_event", { title: "x", start: "2026-12-05T15:00" }]] },
    { text: "캘린더 권한이 꺼져 있어 추가하지 못했습니다." },
    { text: '{"ok":true,"issues":[]}' },
  ]);
  const { events, emit } = collect();
  const r = await runAgent({ provider, body: base({ capabilities: [] }), emit });
  assert.equal(r.status, "completed");
  assert.ok(!events.some((e) => e[0] === "device_tools"));
  assert.ok(!provider.calls[1].tools.some((t) => t.function.name.startsWith("calendar")));
});

test("읽지 않은 주소가 답에 있으면 경고한다", async () => {
  const provider = scripted([
    { text: '{"mode":"task","title":"계산","steps":["계산"]}' },
    { tools: [["calculate", { expression: "1+1" }]] },
    { text: "2입니다. 출처: https://made-up.example.org/page" },
    { text: '{"ok":true,"issues":[]}' },
  ]);
  const { events, emit } = collect();
  await runAgent({ provider, body: base(), emit });
  assert.equal(events.at(-1)[1].verification.status, "warning");
});

test("모델 장애와 단계 초과는 오류로 끝난다", async () => {
  const a = collect();
  const r = await runAgent({ provider: scripted([{ text: '{"mode":"chat","title":"t","steps":[]}' }, new Error("down")]), body: base(), emit: a.emit });
  assert.equal(r.status, "failed");
  assert.equal(a.events.at(-1)[1].code, "model_unavailable");

  const loop = Array.from({ length: LIMITS.maxIterations }, () => ({ tools: [["calculate", { expression: "1+1" }]] }));
  const b = collect();
  const r2 = await runAgent({ provider: scripted([{ text: '{"mode":"task","title":"t","steps":["a"]}' }, ...loop.slice(0, -1), { text: "" }]), body: base(), emit: b.emit });
  assert.equal(r2.status, "failed");
  assert.equal(b.events.at(-1)[1].code, "incomplete");
});

test("입력 정리: 길이 제한과 잘못된 상태 거절", async () => {
  const req = sanitizeRequest({
    messages: [{ role: "assistant", content: "앞" }, { role: "user", content: "x".repeat(20000) }],
    files: [{ id: "a b<", name: 'n"<x>', kind: "csv", text: "y".repeat(100000) }],
    memories: [{ content: " 서술형 선호 " }, { content: "" }], capabilities: ["calendar", "root"], timezone: "Nope/Zone",
  });
  assert.equal(req.history.length, 1);
  assert.equal(req.history[0].content.length, LIMITS.messageChars);
  assert.equal(req.files[0].text.length, LIMITS.fileChars);
  assert.equal(req.files[0].truncated, true);
  assert.equal(req.files[0].id, "ab");
  assert.deepEqual(req.memories, ["서술형 선호"]);
  assert.deepEqual(req.capabilities, ["calendar"]);
  assert.equal(req.timezone, "Asia/Seoul");
  assert.match(systemPrompt(req, null, new Date("2026-12-04T13:00:00Z")), /2026년 12월 4일 금요일 22:00/);

  const { events, emit } = collect();
  const r = await runAgent({ provider: scripted([]), emit, body: base({ resume: { state: { v: 1, messages: [] }, tool_results: [] } }) });
  assert.equal(r.status, "failed");
  assert.equal(events[0][1].code, "bad_state");
});
