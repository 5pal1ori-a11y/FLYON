from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException


class ApiError(Exception):
    def __init__(self, status: int, code: str, message: str, headers: dict | None = None):
        self.status, self.code, self.message, self.headers = status, code, message, headers


def _body(code: str, message: str) -> dict:
    return {"error": {"code": code, "message": message}}


def install(app: FastAPI) -> None:
    @app.exception_handler(ApiError)
    async def _api_error(_: Request, exc: ApiError):
        return JSONResponse(_body(exc.code, exc.message), status_code=exc.status, headers=exc.headers)

    @app.exception_handler(StarletteHTTPException)
    async def _http_error(_: Request, exc: StarletteHTTPException):
        codes = {401: "unauthorized", 403: "forbidden", 404: "not_found", 405: "method_not_allowed"}
        return JSONResponse(_body(codes.get(exc.status_code, "http_error"), str(exc.detail)), status_code=exc.status_code)

    @app.exception_handler(RequestValidationError)
    async def _validation_error(_: Request, exc: RequestValidationError):
        first = exc.errors()[0] if exc.errors() else {}
        field = ".".join(str(x) for x in first.get("loc", []) if x != "body")
        return JSONResponse(_body("validation_error", f"입력값을 확인해 주세요: {field} ({first.get('msg', '')})"), status_code=422)


# 자주 쓰는 오류
def unauthorized(message: str = "로그인이 필요해요.") -> ApiError:
    return ApiError(401, "unauthorized", message, {"WWW-Authenticate": "Bearer"})


def forbidden(message: str = "권한이 없어요.") -> ApiError:
    return ApiError(403, "forbidden", message)


def not_found(what: str = "항목") -> ApiError:
    return ApiError(404, "not_found", f"{josa(what, '을', '를')} 찾을 수 없어요.")


def josa(word: str, with_final: str, without_final: str) -> str:
    """받침 유무에 맞는 조사를 붙인다. 예: josa("이어폰", "을", "를") → "이어폰을". 한글로 끝나지 않으면 받침 없는 쪽을 쓴다."""
    last = word.rstrip().rstrip("'\")]》」”’")[-1:] if word.strip() else ""  # 따옴표·괄호로 끝나면 그 앞 글자를 본다
    has_final = bool(last) and "가" <= last <= "힣" and (ord(last) - 0xAC00) % 28 != 0
    if last.isdigit():
        has_final = last in "013678"
    if with_final == "으로" and "가" <= last <= "힣" and (ord(last) - 0xAC00) % 28 == 8:
        has_final = False  # ㄹ 받침 뒤에는 '로' (예: 서울로)
    return f"{word}{with_final if has_final else without_final}"
