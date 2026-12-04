const KNOWN: Record<string, string> = {
  RATE_LIMIT: '너무 자주 시도했어요. 잠시 후 다시 해 주세요.',
  AUTH_REQUIRED: '로그인이 필요해요.',
  NOT_ALLOWED: '권한이 없어요.',
  '23505': '이미 처리된 요청이에요.',
  '42501': '권한이 없어요. 이용이 제한된 계정일 수 있어요.',
  '23514': '입력한 값을 다시 확인해 주세요.',
  invalid_credentials: '이메일 또는 비밀번호가 맞지 않아요.',
  email_not_confirmed: '이메일 인증이 아직 끝나지 않았어요. 받은 메일의 링크를 눌러 주세요.',
  user_already_exists: '이미 가입한 이메일이에요.',
  weak_password: '비밀번호가 너무 쉬워요. 8자 이상으로 정해 주세요.',
  over_email_send_rate_limit: '메일을 너무 자주 요청했어요. 잠시 후 다시 해 주세요.',
};

/** 서버 오류를 사용자에게 보여 줄 문장으로 바꾼다. 서버 함수는 hint 에 안내 문장을 담아 보낸다. */
export function errorMessage(error: unknown): string {
  if (!error) return '알 수 없는 오류가 발생했어요.';
  const e = error as { message?: string; hint?: string; code?: string };
  if (e.hint && /[가-힣]/.test(e.hint)) return e.hint;
  if (e.code && KNOWN[e.code]) return KNOWN[e.code];
  const msg = e.message ?? '';
  for (const key of Object.keys(KNOWN)) if (msg.includes(key)) return KNOWN[key];
  if (/network|fetch|Failed to fetch|timeout/i.test(msg)) return '네트워크 연결을 확인해 주세요.';
  return '문제가 생겼어요. 잠시 후 다시 시도해 주세요.';
}
