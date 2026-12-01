#!/usr/bin/env python3
"""스쿨데이 커뮤니티 서버 점검 (deploy-backend 워크플로에서 실행).

임시 키(SCHOOLDAY_TEST_KEY)로 테스트 계정 4개를 만들어 실제 서버에서 주요 흐름을 돌려 보고,
끝나면 계정을 모두 탈퇴시켜 흔적을 지운다. 환경변수: BASE, ANON_KEY, TEST_KEY
"""
import json
import os
import secrets
import sys
import time
import urllib.error
import urllib.request

BASE = os.environ["BASE"]
ANON = os.environ["ANON_KEY"]
TEST_KEY = os.environ["TEST_KEY"]
SCHOOL = {"school_id": "TEST-0000001", "school_name": "점검용 학교", "school_level": "고등"}

passed = 0


def call(method, path, body=None, session=None, test=False):
    headers = {"apikey": ANON, "Authorization": "Bearer " + ANON, "Content-Type": "application/json"}
    if session:
        headers["x-schoolday-session"] = session
    if test:
        headers["x-schoolday-test"] = TEST_KEY
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(BASE + path, method=method, data=data, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as error:
        raw = error.read()
        try:
            return error.code, json.loads(raw or b"{}")
        except ValueError:
            return error.code, {"raw": raw[:200].decode("utf-8", "replace")}


def check(name, condition, detail=""):
    global passed
    if not condition:
        print(f"FAIL  {name}  {detail}")
        raise SystemExit(1)
    passed += 1
    print(f"ok    {name}")


def join(tag):
    nickname = "t" + secrets.token_hex(3) + tag
    body = {"test_sub": secrets.token_hex(8), "nickname": nickname, "age_confirmed": True, "agreed": True, **SCHOOL}
    status, data = call("POST", "/join", body, test=True)
    return status, data, nickname


def main():
    sessions = []
    try:
        # 임시 키가 함수에 반영될 때까지 기다린다.
        status, data, nick_a = 0, {}, ""
        for _ in range(30):
            status, data, nick_a = join("A")
            if status == 200:
                break
            time.sleep(4)
        check("테스트 계정 가입", status == 200 and len(data.get("session", "")) == 64, f"{status} {data}")
        a = data["session"]
        sessions.append(a)
        users = {}
        for tag in "BCD":
            status, data, nickname = join(tag)
            check(f"가입 {tag}", status == 200, f"{status} {data}")
            users[tag] = (data["session"], nickname)
            sessions.append(data["session"])
        b, c, d = users["B"][0], users["C"][0], users["D"][0]

        status, _ = call("GET", "/posts")
        check("로그인 없이 글 목록 → 401", status == 401, str(status))
        status, _ = call("POST", "/join", {"test_sub": "x", "nickname": "minor01", "age_confirmed": False, "agreed": True, **SCHOOL}, test=True)
        check("만 14세 미확인 가입 → 403", status == 403, str(status))
        status, _ = call("POST", "/join", {"identity_token": "not-a-token", "nickname": "fake01", "age_confirmed": True, "agreed": True, **SCHOOL})
        check("가짜 Apple 토큰 가입 → 401", status == 401, str(status))
        status, _ = call("POST", "/join", {"test_sub": "y", "nickname": nick_a, "age_confirmed": True, "agreed": True, **SCHOOL}, test=True)
        check("이미 쓰는 닉네임 → 409", status == 409, str(status))

        status, data = call("GET", "/me", session=a)
        check("내 정보", status == 200 and data.get("nickname") == nick_a, f"{status} {data}")

        status, data = call("POST", "/posts", {"channel": "free", "title": "점검용 글입니다", "body": "자동 점검이 끝나면 지워져요."}, session=a)
        check("글쓰기", status == 200 and data["post"]["mine"] is True and data["post"]["level"] == "고등", f"{status} {data}")
        post_id = data["post"]["id"]
        check("응답에 학교 이름이 없음", "school_name" not in json.dumps(data) and "점검용 학교" not in json.dumps(data, ensure_ascii=False))

        for label, body in [
            ("욕설", "이런 병신 같은"), ("링크", "여기 봐 https://example.com"), ("전화번호", "연락줘 010-1234-5678"),
        ]:
            status, _ = call("POST", "/posts", {"channel": "free", "title": "막혀야 하는 글", "body": body}, session=a)
            check(f"{label} 포함 글 → 422", status == 422, str(status))
        status, data = call("POST", "/posts", {"channel": "school", "title": "학교생활 게시판 점검", "body": "자동 점검이 끝나면 지워져요."}, session=a)
        check("학교생활 게시판에 글쓰기", status == 200 and data["post"]["channel"] == "school", f"{status} {data}")
        status, data = call("POST", "/posts", {"channel": "meal", "title": "급식 이야기 점검", "body": "자동 점검이 끝나면 지워져요."}, session=a)
        check("급식 이야기 게시판에 글쓰기", status == 200 and data["post"]["channel"] == "meal", f"{status} {data}")
        status, _ = call("POST", "/posts", {"channel": "nope", "title": "게시판 오류", "body": "내용"}, session=a)
        check("없는 게시판 → 400", status == 400, str(status))
        status, _ = call("POST", "/posts", {"channel": "free", "title": "a", "body": "내용"}, session=a)
        check("너무 짧은 제목 → 400", status == 400, str(status))

        status, data = call("GET", "/posts?scope=all&sort=latest", session=b)
        check("다른 회원의 전체 글 목록에 보임", status == 200 and any(p["id"] == post_id for p in data["posts"]), f"{status}")
        status, data = call("GET", "/posts?scope=school&sort=popular&channel=free", session=b)
        check("우리 학교 · 인기 · 게시판 필터", status == 200 and any(p["id"] == post_id for p in data["posts"]), f"{status}")
        status, data = call("GET", "/posts?scope=all&channel=lost", session=b)
        check("다른 게시판에는 안 보임", status == 200 and all(p["id"] != post_id for p in data["posts"]), f"{status}")

        status, data = call("POST", f"/posts/{post_id}/like", session=b)
        check("추천", status == 200 and data == {"liked": True, "like_count": 1}, f"{status} {data}")
        status, data = call("POST", f"/posts/{post_id}/like", session=b)
        check("추천 취소", status == 200 and data == {"liked": False, "like_count": 0}, f"{status} {data}")

        status, data = call("POST", f"/posts/{post_id}/comments", {"body": "점검용 댓글"}, session=b)
        check("댓글 쓰기", status == 200 and data["comment"]["mine"] is True, f"{status} {data}")
        comment_id = data["comment"]["id"]
        status, data = call("POST", f"/posts/{post_id}/comments", {"body": "점검용 답글", "parent_id": comment_id}, session=a)
        check("답글 쓰기", status == 200 and data["comment"]["parent_id"] == comment_id, f"{status} {data}")
        reply_id = data["comment"]["id"]
        status, _ = call("POST", f"/posts/{post_id}/comments", {"body": "답글의 답글", "parent_id": reply_id}, session=b)
        check("답글에 답글 → 400", status == 400, str(status))
        status, _ = call("POST", f"/posts/{post_id}/comments", {"body": "씨발"}, session=b)
        check("욕설 댓글 → 422", status == 422, str(status))
        status, data = call("GET", f"/posts/{post_id}", session=a)
        check("글 상세와 댓글 수", status == 200 and len(data["comments"]) == 2 and data["post"]["comment_count"] == 2
              and data["comments"][0]["mine"] is False and data["comments"][0]["is_author"] is False
              and data["comments"][1]["parent_id"] == comment_id, f"{status} {data}")

        status, data = call("GET", "/posts?scope=all&q=" + urllib.request.quote("점검용 글"), session=b)
        check("검색", status == 200 and any(p["id"] == post_id for p in data["posts"]), f"{status}")
        status, data = call("GET", "/posts?scope=all&q=" + urllib.request.quote("없는검색어zz"), session=b)
        check("검색 결과 없음", status == 200 and all(p["id"] != post_id for p in data["posts"]), f"{status}")
        status, data = call("GET", "/posts?scope=all&sort=popular&period=day", session=b)
        check("오늘 인기", status == 200 and isinstance(data.get("posts"), list), f"{status}")
        status, data = call("POST", f"/posts/{post_id}/like", session=b)
        status, data = call("GET", "/me/likes", session=b)
        check("내가 추천한 글", status == 200 and any(p["id"] == post_id for p in data["posts"]), f"{status} {data}")
        call("POST", f"/posts/{post_id}/like", session=b)
        status, data = call("GET", "/me/posts", session=a)
        check("내가 쓴 글", status == 200 and any(p["id"] == post_id and p["mine"] for p in data["posts"]), f"{status}")
        status, data = call("GET", "/me/comments", session=b)
        check("내가 쓴 댓글", status == 200 and any(c["post"]["id"] == post_id for c in data["comments"]), f"{status} {data}")

        status, _ = call("DELETE", f"/posts/{post_id}", session=b)
        check("남의 글 삭제 → 403", status == 403, str(status))
        status, _ = call("DELETE", f"/comments/{comment_id}", session=a)
        check("남의 댓글 삭제 → 403", status == 403, str(status))
        status, _ = call("POST", "/reports", {"target_type": "post", "target_id": post_id, "reason": "abuse"}, session=a)
        check("내 글 신고 → 400", status == 400, str(status))

        # 차단: C가 A를 차단하면 A의 글이 C에게 안 보인다.
        status, _ = call("POST", "/blocks", {"target_type": "post", "target_id": post_id}, session=c)
        check("차단", status == 200, str(status))
        status, data = call("GET", "/posts?scope=all", session=c)
        check("차단한 사용자의 글이 목록에서 빠짐", status == 200 and all(p["id"] != post_id for p in data["posts"]), f"{status}")
        status, data = call("GET", "/blocks", session=c)
        check("차단 목록", status == 200 and data["blocks"] == [{"nickname": nick_a}], f"{status} {data}")
        status, _ = call("DELETE", "/blocks?nickname=" + urllib.request.quote(nick_a), session=c)
        status2, data = call("GET", "/blocks", session=c)
        check("차단 풀기", status == 200 and status2 == 200 and data["blocks"] == [], f"{status} {data}")

        # 신고: 서로 다른 3명이 신고하면 자동으로 가려진다. 같은 사람이 여러 번 신고해도 한 번으로 센다.
        for who in (b, b, c):
            status, _ = call("POST", "/reports", {"target_type": "post", "target_id": post_id, "reason": "bullying"}, session=who)
            check("신고 접수", status == 200, str(status))
        status, _ = call("GET", f"/posts/{post_id}", session=d)
        check("2명 신고까지는 보임", status == 200, str(status))
        status, _ = call("POST", "/reports", {"target_type": "post", "target_id": post_id, "reason": "privacy", "detail": "점검"}, session=d)
        check("세 번째 신고", status == 200, str(status))
        status, _ = call("GET", f"/posts/{post_id}", session=d)
        check("3명 신고 후 다른 회원에게 안 보임 → 404", status == 404, str(status))
        status, data = call("GET", "/posts?scope=all", session=d)
        check("3명 신고 후 목록에서 빠짐", status == 200 and all(p["id"] != post_id for p in data["posts"]), f"{status}")

        status, data = call("POST", "/school", {"school_id": "TEST-0000002", "school_name": "점검용 학교2", "school_level": "중등"}, session=d)
        check("학교 변경", status == 200 and data.get("school_id") == "TEST-0000002", f"{status} {data}")
        status, _ = call("POST", "/school", {"school_id": "TEST-0000003", "school_name": "점검용 학교3", "school_level": "중등"}, session=d)
        check("30일 안에 다시 변경 → 429", status == 429, str(status))

        status, _ = call("DELETE", f"/comments/{comment_id}", session=b)
        check("내 댓글 삭제", status == 200, str(status))
        status, _ = call("DELETE", f"/posts/{post_id}", session=a)
        check("내 글 삭제", status == 200, str(status))
    finally:
        for session in sessions:
            status, _ = call("DELETE", "/me", session=session)
            print(f"cleanup DELETE /me → {status}")
    status, _ = call("GET", "/me", session=sessions[0])
    check("탈퇴 후 세션이 더 이상 통하지 않음 → 401", status == 401, str(status))
    print(f"\n{passed} checks passed")


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as error:  # noqa: BLE001
        print("ERROR", repr(error))
        sys.exit(1)
