// 계산 엔진. 모델이 암산하지 않도록 수식을 실제로 계산한다.
// eval 을 쓰지 않는다. 숫자, + - * / ^, 괄호, 뒤에 붙는 %(백분율), 함수와 상수만 허용한다.

const FUNCTIONS = {
  sqrt: [1, 1, (a) => Math.sqrt(a)],
  abs: [1, 1, (a) => Math.abs(a)],
  floor: [1, 1, (a) => Math.floor(a)],
  ceil: [1, 1, (a) => Math.ceil(a)],
  round: [1, 2, (a, n = 0) => { const f = Math.pow(10, n); return Math.round((a + Number.EPSILON) * f) / f; }],
  ln: [1, 1, (a) => Math.log(a)],
  log: [1, 1, (a) => Math.log10(a)],
  log2: [1, 1, (a) => Math.log2(a)],
  exp: [1, 1, (a) => Math.exp(a)],
  sin: [1, 1, (a) => Math.sin(a)],
  cos: [1, 1, (a) => Math.cos(a)],
  tan: [1, 1, (a) => Math.tan(a)],
  pow: [2, 2, (a, b) => Math.pow(a, b)],
  mod: [2, 2, (a, b) => { if (b === 0) throw new CalcError("0으로 나눌 수 없습니다"); return a % b; }],
  min: [1, 50, (...xs) => Math.min(...xs)],
  max: [1, 50, (...xs) => Math.max(...xs)],
  sum: [1, 50, (...xs) => xs.reduce((s, x) => s + x, 0)],
  avg: [1, 50, (...xs) => xs.reduce((s, x) => s + x, 0) / xs.length],
};
const CONSTANTS = { pi: Math.PI, e: Math.E };

export class CalcError extends Error {}

function tokenize(src) {
  const tokens = [];
  let i = 0;
  while (i < src.length) {
    const c = src[i];
    if (/\s/.test(c)) { i++; continue; }
    if (/[0-9.]/.test(c)) {
      let j = i;
      // 1,234,567 같은 자릿수 쉼표는 숫자 사이에 있을 때만 허용
      while (j < src.length && (/[0-9.]/.test(src[j]) || (src[j] === "," && /[0-9]{3}/.test(src.slice(j + 1, j + 4)) && !/[0-9]/.test(src[j + 4] || "")))) j++;
      let text = src.slice(i, j).replace(/,/g, "");
      if (/[eE]/.test(src[j] || "") && /[-+0-9]/.test(src[j + 1] || "")) {
        let k = j + 1;
        if (/[-+]/.test(src[k])) k++;
        if (/[0-9]/.test(src[k] || "")) {
          while (k < src.length && /[0-9]/.test(src[k])) k++;
          text = src.slice(i, k).replace(/,/g, "");
          j = k;
        }
      }
      if (!/^(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$/.test(text)) throw new CalcError(`숫자를 읽을 수 없습니다: ${text}`);
      tokens.push({ t: "num", v: parseFloat(text) });
      i = j;
      continue;
    }
    if (/[a-zA-Z_]/.test(c)) {
      let j = i;
      while (j < src.length && /[a-zA-Z0-9_]/.test(src[j])) j++;
      tokens.push({ t: "id", v: src.slice(i, j).toLowerCase() });
      i = j;
      continue;
    }
    if (c === "*" && src[i + 1] === "*") { tokens.push({ t: "op", v: "^" }); i += 2; continue; }
    if ("+-*/^%(),".includes(c)) { tokens.push({ t: "op", v: c }); i++; continue; }
    if (c === "×" || c === "x" || c === "X") { tokens.push({ t: "op", v: "*" }); i++; continue; }
    if (c === "÷") { tokens.push({ t: "op", v: "/" }); i++; continue; }
    if (c === "−") { tokens.push({ t: "op", v: "-" }); i++; continue; }
    throw new CalcError(`허용되지 않는 문자입니다: ${c}`);
  }
  return tokens;
}

export function evaluate(expression) {
  if (typeof expression !== "string" || !expression.trim()) throw new CalcError("수식이 비어 있습니다");
  if (expression.length > 500) throw new CalcError("수식이 너무 깁니다");
  const tokens = tokenize(expression);
  let pos = 0;
  let depth = 0;
  const peek = () => tokens[pos];
  const isOp = (v) => peek() && peek().t === "op" && peek().v === v;
  const take = (v) => { if (!isOp(v)) throw new CalcError(`'${v}' 가 필요합니다`); pos++; };

  function expr() {
    let left = term();
    while (isOp("+") || isOp("-")) {
      const op = tokens[pos++].v;
      const right = term();
      left = op === "+" ? left + right : left - right;
    }
    return left;
  }
  function term() {
    let left = unary();
    while (isOp("*") || isOp("/")) {
      const op = tokens[pos++].v;
      const right = unary();
      if (op === "/") {
        if (right === 0) throw new CalcError("0으로 나눌 수 없습니다");
        left = left / right;
      } else left = left * right;
    }
    return left;
  }
  function unary() {
    if (isOp("-")) { pos++; return -unary(); }
    if (isOp("+")) { pos++; return unary(); }
    return power();
  }
  function power() {
    const base = postfix();
    if (isOp("^")) { pos++; return Math.pow(base, unary()); }
    return base;
  }
  function postfix() {
    let value = primary();
    while (isOp("%")) { pos++; value = value / 100; }
    return value;
  }
  function primary() {
    const tok = peek();
    if (!tok) throw new CalcError("수식이 끝나지 않았습니다");
    if (tok.t === "num") { pos++; return tok.v; }
    if (tok.t === "id") {
      pos++;
      if (isOp("(")) {
        const fn = FUNCTIONS[tok.v];
        if (!fn) throw new CalcError(`모르는 함수입니다: ${tok.v}`);
        pos++;
        const args = [];
        if (!isOp(")")) {
          args.push(nested());
          while (isOp(",")) { pos++; args.push(nested()); }
        }
        take(")");
        if (args.length < fn[0] || args.length > fn[1]) throw new CalcError(`${tok.v} 함수의 인자 개수가 맞지 않습니다`);
        return fn[2](...args);
      }
      if (tok.v in CONSTANTS) return CONSTANTS[tok.v];
      throw new CalcError(`모르는 이름입니다: ${tok.v}`);
    }
    if (tok.t === "op" && tok.v === "(") {
      pos++;
      const value = nested();
      take(")");
      return value;
    }
    throw new CalcError(`잘못된 위치의 기호입니다: ${tok.v}`);
  }
  function nested() {
    if (++depth > 60) throw new CalcError("괄호가 너무 깊습니다");
    const value = expr();
    depth--;
    return value;
  }

  const value = expr();
  if (pos < tokens.length) throw new CalcError("수식을 끝까지 해석하지 못했습니다");
  if (!Number.isFinite(value)) throw new CalcError("결과가 유한한 수가 아닙니다");
  return value;
}

// 부동소수 오차(0.1+0.2)를 숨기지 않되 표시용으로 유효숫자 12자리까지 정리한다.
export function formatNumber(value) {
  const cleaned = Number(value.toPrecision(12));
  const abs = Math.abs(cleaned);
  if (abs !== 0 && (abs >= 1e15 || abs < 1e-6)) return cleaned.toExponential();
  const [intPart, frac] = String(cleaned).split(".");
  const sign = intPart.startsWith("-") ? "-" : "";
  const digits = intPart.replace("-", "").replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  return sign + digits + (frac ? "." + frac : "");
}

export function calculate(expression) {
  const value = evaluate(expression);
  return { expression, value: Number(value.toPrecision(12)), formatted: formatNumber(value) };
}
