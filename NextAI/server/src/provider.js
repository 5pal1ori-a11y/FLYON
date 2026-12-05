// 모델 공급자 추상화. 에이전트 코드는 여기의 chat() 만 부른다.
// 지금은 Cloudflare Workers AI 에서 돌아가는 공개 가중치 모델을 쓴다. 다른 공급자나 자체 모델로 바꿀 때는
// 같은 모양({ text, toolCalls, truncated, model })을 돌려주는 run 함수만 바꾸면 된다.

// 작업 등급별 모델 순서. 앞의 모델이 실패하면 다음 모델로 넘어간다.
// 모두 가중치가 공개된 모델이다. (Qwen: Alibaba, GLM: Z.ai, Mistral Small: Mistral AI)
const QWEN = "@cf/qwen/qwen3.8-27b";
const GLM = "@cf/zai-org/glm-5.3";
const MISTRAL = "@cf/mistralai/mistral-small-3.1-24b-instruct";

export const MODEL_TIERS = {
  main: [QWEN, GLM, MISTRAL],
  fast: [QWEN, GLM, MISTRAL],
};

// 모델별 추가 옵션. 긴 내부 추론을 끄면 응답이 몇 배 빨라지고 사용량도 줄어든다.
// (계획·실행·검증을 단계로 나눠 두었기 때문에 모델 안의 긴 추론 없이도 결과가 같았다. test/live.mjs 로 확인)
export const MODEL_OPTIONS = {
  [QWEN]: { chat_template_kwargs: { enable_thinking: false } },
  [GLM]: { reasoning_effort: "low" },
};

export class ModelError extends Error {}

function parseArguments(raw) {
  if (raw && typeof raw === "object") return raw;
  if (typeof raw !== "string" || !raw.trim()) return {};
  try {
    const value = JSON.parse(raw);
    return value && typeof value === "object" ? value : {};
  } catch { return null; }
}

// 일부 모델은 도구 호출 id 형식(영숫자 9자)을 강제한다. 모델을 바꿔 가며 써도 되도록 직접 만든다.
export function newCallId() {
  const alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
  const bytes = crypto.getRandomValues(new Uint8Array(9));
  return Array.from(bytes, (b) => alphabet[b % alphabet.length]).join("");
}

export function normalize(out, model) {
  let message = null;
  let finish = null;
  if (out && Array.isArray(out.choices) && out.choices[0]) {
    message = out.choices[0].message || {};
    finish = out.choices[0].finish_reason || null;
  } else if (out && (out.response !== undefined || out.tool_calls)) {
    message = { content: typeof out.response === "string" ? out.response : out.response ? JSON.stringify(out.response) : "", tool_calls: out.tool_calls };
  }
  if (!message) throw new ModelError("모델 응답 형식을 해석할 수 없습니다");
  const toolCalls = [];
  for (const call of message.tool_calls || []) {
    const fn = call.function || call;
    const args = parseArguments(fn.arguments);
    if (!fn.name) continue;
    toolCalls.push({ id: newCallId(), name: String(fn.name), arguments: args, invalid: args === null });
  }
  // message.reasoning(모델의 내부 추론)은 읽지도, 밖으로 내보내지도 않는다.
  const text = typeof message.content === "string" ? message.content.trim() : "";
  return { text, toolCalls, truncated: finish === "length", model, neurons: (out.usage && out.usage.neurons) || 0 };
}

export function makeProvider(run, tiers = MODEL_TIERS, options = MODEL_OPTIONS) {
  return {
    async chat({ tier = "main", messages, tools, schema, maxTokens = 4000, temperature = 0.3 }) {
      const input = { messages, max_tokens: maxTokens, temperature };
      if (tools && tools.length) input.tools = tools;
      if (schema) input.response_format = { type: "json_schema", json_schema: { name: schema.name, schema: schema.schema } };
      let lastError = null;
      for (const model of tiers[tier] || tiers.main) {
        try {
          const body = { ...input, ...(options[model] || {}) };
          const result = normalize(await run(model, body), model);
          if (!result.text && result.toolCalls.length === 0) throw new ModelError("모델이 빈 응답을 돌려주었습니다");
          return result;
        } catch (error) {
          lastError = error;
        }
      }
      throw new ModelError(lastError && lastError.message ? lastError.message : "모델을 호출하지 못했습니다");
    },
  };
}

// Worker 안에서는 AI 바인딩을 쓴다.
export function bindingRunner(ai) {
  return (model, input) => ai.run(model, input);
}

// 로컬 테스트용: Cloudflare REST API 로 같은 모델을 부른다.
export function restRunner(accountId, token) {
  return async (model, input) => {
    const res = await fetch(`https://api.cloudflare.com/client/v4/accounts/${accountId}/ai/run/${model}`, {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      body: JSON.stringify(input),
    });
    const data = await res.json();
    if (!res.ok || !data.success) throw new ModelError(`HTTP ${res.status}: ${JSON.stringify(data.errors || data).slice(0, 300)}`);
    return data.result;
  };
}

export function parseJson(text) {
  if (!text) return null;
  try { return JSON.parse(text); } catch { /* 아래에서 다시 시도 */ }
  const match = text.match(/\{[\s\S]*\}/);
  if (!match) return null;
  try { return JSON.parse(match[0]); } catch { return null; }
}
