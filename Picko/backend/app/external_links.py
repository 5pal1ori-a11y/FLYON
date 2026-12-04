"""API 로 연결하지 못한 쇼핑몰의 '검색 페이지로 가는 링크'.

상품·가격을 가져오지 않는다(긁어오지 않는다). 사용자가 직접 그 쇼핑몰 검색 결과를 열어 보게 할 뿐이다.
제휴 링크가 아니며, Picko 가 가격을 비교해 주지 않는다는 점을 앱에서 함께 알린다.
주소 형식이 바뀌면 여기만 고쳐 다시 배포하면 된다(앱 업데이트 불필요).
"""
from urllib.parse import quote

# (이름, 검색 주소 앞부분). 뒤에 URL 인코딩한 검색어를 붙인다.
SITES: list[tuple[str, str]] = [
    ("쿠팡", "https://www.coupang.com/np/search?q="),
    ("네이버쇼핑", "https://search.shopping.naver.com/search/all?query="),
    ("컬리", "https://www.kurly.com/search?sword="),
    ("이마트몰", "https://emart.ssg.com/search.ssg?query="),
    ("G마켓", "https://www.gmarket.co.kr/n/search?keyword="),
    ("옥션", "https://www.auction.co.kr/n/search?keyword="),
    ("다나와", "https://search.danawa.com/dsearch.php?query="),
    ("올리브영", "https://www.oliveyoung.co.kr/store/search/getSearchMain.do?query="),
    ("무신사", "https://www.musinsa.com/search/goods?keyword="),
    ("오늘의집", "https://ohou.se/search/index?query="),
]


def links_for(keyword: str) -> list[dict]:
    encoded = quote(keyword.strip(), safe="")
    return [{"name": name, "url": prefix + encoded} for name, prefix in SITES]
