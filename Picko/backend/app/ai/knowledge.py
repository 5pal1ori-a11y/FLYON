"""Picko 엔진의 지식 사전. 외부 AI API 없이 서버 안에서만 쓰는 데이터다.

- 상품 유형: 사람들이 부르는 여러 이름(별칭) → 쇼핑몰 검색어, 카테고리
- 조건 표현: "조용한", "자취방" 같은 말 → 상품명에서 찾아볼 단어
- 브랜드, 선물 아이디어, 잡담 판별

여기에 상품(이름·가격)은 넣지 않는다. 상품은 항상 공급처 검색 결과에서만 온다.
사전에 없는 말은 intent.py 의 일반 규칙이 처리하므로, 항목을 추가하면 이해 범위만 넓어진다.
"""
import re
from dataclasses import dataclass


@dataclass(frozen=True)
class ProductType:
    keyword: str            # 공급처 검색에 쓸 대표 검색어
    category: str           # categories.slug (대분류)
    aliases: tuple[str, ...] = ()
    related: tuple[str, ...] = ()  # 상품명에 이 중 하나가 있으면 같은 유형으로 본다(검색어와 표기가 달라도)


def _t(keyword: str, category: str, aliases: str = "", related: str = "") -> ProductType:
    split = lambda s: tuple(x.strip() for x in s.split(",") if x.strip())  # noqa: E731
    return ProductType(keyword, category, split(aliases), split(related))


PRODUCT_TYPES: list[ProductType] = [
    # 디지털
    _t("무선 이어폰", "digital", "블루투스 이어폰, 블투 이어폰, 무선이어폰, 이어버드, 이어버즈, 코드리스 이어폰, tws", "이어폰, 이어버드, 버즈, 에어팟"),
    _t("유선 이어폰", "digital", "유선이어폰, 줄 이어폰", "이어폰"),
    _t("헤드폰", "digital", "헤드셋, 무선 헤드폰, 블루투스 헤드폰", "헤드폰, 헤드셋"),
    _t("블루투스 스피커", "digital", "무선 스피커, 휴대용 스피커, 스피커", "스피커"),
    _t("노트북", "digital", "랩탑, 랩톱, 놋북, laptop", "노트북, 랩탑, 북"),
    _t("태블릿", "digital", "태블릿pc, 아이패드, 갤럭시탭", "태블릿, 패드, 탭"),
    _t("스마트폰", "digital", "휴대폰, 핸드폰, 폰, 자급제폰", "스마트폰, 휴대폰, 갤럭시, 아이폰"),
    _t("스마트워치", "digital", "워치, 스마트 워치, 스마트밴드", "워치, 밴드"),
    _t("모니터", "digital", "pc 모니터, 게이밍 모니터", "모니터"),
    _t("키보드", "digital", "기계식 키보드, 무선 키보드", "키보드"),
    _t("마우스", "digital", "무선 마우스, 게이밍 마우스, 버티컬 마우스", "마우스"),
    _t("보조배터리", "digital", "보조 배터리, 파워뱅크, 충전 배터리", "보조배터리, 배터리"),
    _t("충전기", "digital", "고속 충전기, 무선 충전기, 어댑터", "충전기, 어댑터"),
    _t("외장하드", "digital", "외장 ssd, 외장 하드, 외장ssd", "외장"),
    _t("카메라", "digital", "디카, 미러리스, 액션캠", "카메라, 캠"),
    _t("프린터", "digital", "복합기, 잉크젯", "프린터, 복합기"),
    _t("게임기", "digital", "콘솔, 게임 콘솔", "콘솔, 게임기"),
    # 가전
    _t("로봇청소기", "appliances", "로봇 청소기, 로청", "로봇청소기, 로봇 청소기"),
    _t("무선 청소기", "appliances", "무선청소기, 스틱 청소기, 핸디 청소기, 청소기", "청소기"),
    _t("공기청정기", "appliances", "공기 청정기, 공청기", "공기청정기, 청정기"),
    _t("가습기", "appliances", "초음파 가습기, 가열식 가습기", "가습기"),
    _t("제습기", "appliances", "", "제습기"),
    _t("선풍기", "appliances", "서큘레이터, 탁상용 선풍기, 써큘레이터", "선풍기, 서큘레이터"),
    _t("전기히터", "appliances", "히터, 온풍기, 난로, 전기난로", "히터, 온풍기, 난로"),
    _t("전기장판", "appliances", "전기매트, 온수매트, 전기요", "장판, 매트, 전기요"),
    _t("에어프라이어", "appliances", "에어 프라이어", "에어프라이어"),
    _t("전자레인지", "appliances", "전자렌지, 렌지", "전자레인지, 전자렌지"),
    _t("전기밥솥", "appliances", "밥솥, 압력밥솥", "밥솥"),
    _t("커피머신", "appliances", "커피 머신, 캡슐 머신, 에스프레소 머신, 커피메이커", "커피머신, 커피메이커, 에스프레소"),
    _t("전기포트", "appliances", "커피포트, 전기주전자, 무선포트", "포트, 주전자"),
    _t("믹서기", "appliances", "블렌더, 초고속 블렌더", "믹서, 블렌더"),
    _t("헤어드라이기", "appliances", "드라이기, 드라이어, 헤어 드라이어", "드라이기, 드라이어"),
    _t("고데기", "appliances", "매직기, 봉고데기", "고데기, 매직기"),
    _t("전동칫솔", "appliances", "전동 칫솔, 음파칫솔", "칫솔"),
    _t("면도기", "appliances", "전기면도기, 전기 면도기", "면도기"),
    _t("안마기", "appliances", "마사지기, 안마 기기, 마사지건, 목 안마기, 어깨 안마기", "안마, 마사지"),
    _t("체중계", "appliances", "인바디 체중계, 스마트 체중계", "체중계"),
    _t("TV", "appliances", "티비, 텔레비전, 스마트tv", "tv, 티비"),
    _t("냉장고", "appliances", "미니 냉장고, 소형 냉장고", "냉장고"),
    _t("세탁기", "appliances", "미니 세탁기", "세탁기"),
    _t("건조기", "appliances", "의류건조기", "건조기"),
    # 패션
    _t("운동화", "fashion", "스니커즈, 러닝화, 워킹화", "운동화, 스니커즈, 러닝화"),
    _t("백팩", "fashion", "가방, 책가방, 노트북 가방", "백팩, 가방"),
    _t("지갑", "fashion", "반지갑, 카드지갑, 장지갑", "지갑"),
    _t("패딩", "fashion", "롱패딩, 숏패딩, 경량 패딩", "패딩"),
    _t("후드티", "fashion", "후드, 후디, 맨투맨", "후드, 맨투맨"),
    _t("청바지", "fashion", "데님, 진", "청바지, 데님"),
    _t("양말", "fashion", "", "양말"),
    _t("모자", "fashion", "볼캡, 비니", "모자, 캡, 비니"),
    _t("시계", "fashion", "손목시계", "시계"),
    _t("목도리", "fashion", "머플러, 스카프", "목도리, 머플러, 스카프"),
    _t("장갑", "fashion", "", "장갑"),
    _t("우산", "fashion", "양산, 3단 우산", "우산, 양산"),
    # 뷰티
    _t("선크림", "beauty", "자외선 차단제, 썬크림, 선블록", "선크림, 썬크림, 자외선"),
    _t("수분크림", "beauty", "크림, 보습크림", "크림"),
    _t("핸드크림", "beauty", "", "핸드크림"),
    _t("향수", "beauty", "퍼퓸", "향수, 퍼퓸"),
    _t("샴푸", "beauty", "탈모 샴푸", "샴푸"),
    _t("립밤", "beauty", "립스틱, 틴트", "립"),
    _t("스킨케어 세트", "beauty", "화장품 세트, 기초 세트", "세트"),
    # 식품
    _t("영양제", "food", "비타민, 종합비타민, 오메가3, 유산균", "비타민, 영양, 오메가, 유산균"),
    _t("홍삼", "food", "홍삼정, 홍삼 스틱", "홍삼"),
    _t("커피 원두", "food", "원두, 드립백, 캡슐 커피", "원두, 커피"),
    _t("견과류", "food", "하루견과", "견과"),
    _t("생수", "food", "물", "생수"),
    _t("과일 선물세트", "food", "과일 세트, 과일바구니", "과일"),
    _t("차 선물세트", "food", "차 세트, 티 세트", "차, 티"),
    _t("라면", "food", "봉지라면, 컵라면, 사발면", "라면, 면"),
    _t("즉석밥", "food", "햇반, 컵밥, 즉석 밥", "밥"),
    _t("만두", "food", "냉동만두, 물만두, 군만두, 교자", "만두, 교자"),
    _t("두부", "food", "순두부, 연두부", "두부"),
    _t("김치", "food", "포기김치, 배추김치, 깍두기", "김치, 깍두기"),
    _t("쌀", "food", "백미, 햅쌀, 현미, 잡곡", "쌀, 미, 곡"),
    _t("과자", "food", "스낵, 쿠키, 비스킷", "과자, 스낵, 쿠키, 칩"),
    _t("우유", "food", "멸균우유, 두유", "우유, 두유, 밀크"),
    _t("계란", "food", "달걀", "계란, 달걀, 란"),
    _t("닭가슴살", "food", "닭 가슴살, 닭가슴", "닭가슴살"),
    _t("삼겹살", "food", "돼지고기, 목살", "삼겹, 목살, 돼지"),
    _t("소고기", "food", "한우, 쇠고기, 등심", "소고기, 한우, 등심, 우"),
    _t("밀키트", "food", "간편식, 간편 요리", "밀키트, 키트"),
    _t("냉동식품", "food", "냉동 식품, 냉동 간편식", "냉동"),
    _t("김", "food", "조미김, 도시락김, 김밥김", "김"),
    _t("참치캔", "food", "참치, 통조림", "참치"),
    _t("탄산수", "food", "스파클링 워터", "탄산"),
    _t("음료", "food", "주스, 탄산음료, 이온음료", "음료, 주스"),
    _t("단백질 보충제", "food", "프로틴, 단백질 쉐이크, 단백질", "프로틴, 단백질"),
    _t("초콜릿", "food", "초콜렛, 쵸콜릿", "초콜릿, 초콜렛"),
    _t("시리얼", "food", "그래놀라, 오트밀", "시리얼, 그래놀라, 오트"),
    # 생활·가구
    _t("텀블러", "living", "보온병, 보냉병", "텀블러, 보온병"),
    _t("수건", "living", "타월, 타올", "수건, 타월"),
    _t("디퓨저", "living", "방향제, 캔들", "디퓨저, 방향제, 캔들"),
    _t("무드등", "living", "수면등, 조명, 스탠드", "무드등, 조명, 스탠드"),
    _t("베개", "furniture", "경추 베개, 메모리폼 베개", "베개"),
    _t("이불", "furniture", "차렵이불, 이불 세트", "이불"),
    _t("매트리스", "furniture", "토퍼", "매트리스, 토퍼"),
    _t("의자", "furniture", "사무용 의자, 컴퓨터 의자, 게이밍 의자", "의자, 체어"),
    _t("책상", "furniture", "컴퓨터 책상, 스탠딩 책상", "책상, 데스크"),
    _t("수납장", "furniture", "선반, 서랍장, 행거", "수납, 선반, 서랍, 행거"),
    # 스포츠
    _t("요가매트", "sports", "요가 매트, 운동 매트", "요가매트, 매트"),
    _t("덤벨", "sports", "아령", "덤벨, 아령"),
    _t("폼롤러", "sports", "", "폼롤러"),
    _t("자전거", "sports", "", "자전거"),
    _t("캠핑 의자", "sports", "캠핑의자", "캠핑"),
    _t("텐트", "sports", "", "텐트"),
    # 유아·반려·자동차·취미
    _t("기저귀", "baby-kids", "", "기저귀"),
    _t("유모차", "baby-kids", "", "유모차"),
    _t("장난감", "baby-kids", "레고, 블록", "장난감, 블록, 레고"),
    _t("강아지 사료", "pets", "애견 사료, 개 사료", "사료"),
    _t("고양이 사료", "pets", "", "사료"),
    _t("고양이 모래", "pets", "", "모래"),
    _t("블랙박스", "car", "", "블랙박스"),
    _t("차량용 방향제", "car", "", "방향제"),
    _t("다이어리", "hobby", "플래너", "다이어리, 플래너"),
    _t("보드게임", "hobby", "", "보드게임"),
    _t("만년필", "hobby", "볼펜, 펜", "만년필, 펜"),
]

# 조건 표현 → 상품명에서 찾아볼 단어. (우선순위 코드, 설명에 쓸 말, 상품명 후보 단어)
PREFERENCES: dict[str, tuple[str | None, str, tuple[str, ...]]] = {
    "조용": ("comfort", "조용한", ("저소음", "무소음", "저소음형", "조용")),
    "소음": ("comfort", "소음이 적은", ("저소음", "무소음")),
    "가벼": ("portability", "가벼운", ("경량", "초경량", "라이트", "가벼운", "슬림")),
    "휴대": ("portability", "들고 다니기 좋은", ("휴대용", "미니", "포터블", "접이식")),
    "작은": ("portability", "작은", ("미니", "소형", "컴팩트")),
    "소형": ("portability", "작은", ("미니", "소형", "컴팩트")),
    "미니": ("portability", "작은", ("미니", "소형", "컴팩트")),
    "대용량": (None, "용량이 큰", ("대용량", "대형")),
    "큰": (None, "큰", ("대형", "대용량", "빅사이즈")),
    "튼튼": ("reliability", "튼튼한", ("내구", "강화", "스테인리스", "메탈")),
    "오래": ("reliability", "오래 쓰는", ("내구", "장시간", "롱배터리", "대용량 배터리")),
    "방수": (None, "방수", ("방수", "생활방수", "ipx")),
    "노이즈캔슬링": (None, "노이즈캔슬링", ("노이즈캔슬링", "노캔", "anc")),
    "노캔": (None, "노이즈캔슬링", ("노이즈캔슬링", "노캔", "anc")),
    "무선": (None, "무선", ("무선", "블루투스", "코드리스")),
    "충전식": (None, "충전식", ("충전식", "usb")),
    "저전력": (None, "전기를 덜 쓰는", ("1등급", "저전력", "절전", "인버터")),
    "전기세": (None, "전기를 덜 쓰는", ("1등급", "저전력", "절전", "인버터")),
    "세척": ("usability", "세척이 쉬운", ("분리세척", "세척", "식기세척기")),
    "간편": ("usability", "쓰기 쉬운", ("간편", "원터치", "자동")),
    "쉬운": ("usability", "쓰기 쉬운", ("간편", "원터치", "자동")),
    "예쁜": ("design", "디자인이 좋은", ("디자인", "감성", "파스텔")),
    "고급": ("design", "고급스러운", ("프리미엄", "고급", "럭셔리")),
    "가성비": ("price", "가성비 좋은", ()),
    "저렴": ("price", "저렴한", ()),
    "무료배송": ("shipping", "무료배송", ()),
}

# 쓰는 상황 → (용도 이름, 상품명 후보 단어)
SITUATIONS: dict[str, tuple[str, tuple[str, ...]]] = {
    "자취": ("자취", ("미니", "소형", "1인", "1인용", "원룸")),
    "원룸": ("자취", ("미니", "소형", "1인", "1인용", "원룸")),
    "1인 가구": ("자취", ("미니", "소형", "1인", "1인용")),
    "사무실": ("사무실", ("사무용", "탁상", "저소음")),
    "회사": ("사무실", ("사무용", "탁상", "저소음")),
    "운동": ("운동", ("스포츠", "방수", "러닝", "피트니스")),
    "헬스": ("운동", ("스포츠", "방수", "피트니스")),
    "러닝": ("운동", ("스포츠", "러닝", "방수")),
    "여행": ("여행", ("휴대용", "여행용", "접이식", "미니")),
    "출장": ("여행", ("휴대용", "여행용", "접이식")),
    "캠핑": ("캠핑", ("캠핑", "휴대용", "아웃도어")),
    "차박": ("캠핑", ("캠핑", "차박", "휴대용")),
    "공부": ("공부", ("학생", "인강", "저소음")),
    "과제": ("공부", ("학생", "사무용", "경량")),
    "인강": ("공부", ("학생", "인강")),
    "게임": ("게임", ("게이밍", "고주사율", "rgb")),
    "게이밍": ("게임", ("게이밍", "고주사율")),
    "재택": ("재택근무", ("사무용", "화상", "저소음")),
    "집들이": ("집들이 선물", ()),
    "생일": ("생일 선물", ()),
    "어버이날": ("어버이날 선물", ()),
    "졸업": ("졸업 선물", ()),
    "입학": ("입학 선물", ()),
    "결혼": ("결혼 선물", ()),
    "명절": ("명절 선물", ()),
    "추석": ("명절 선물", ()),
    "설날": ("명절 선물", ()),
}

BRANDS: dict[str, tuple[str, ...]] = {
    "삼성": ("삼성전자", "samsung", "갤럭시"), "LG": ("엘지", "lg전자", "엘지전자"), "애플": ("apple", "아이폰", "에어팟", "맥북", "아이패드"),
    "소니": ("sony",), "보스": ("bose",), "JBL": ("제이비엘",), "샤오미": ("xiaomi", "미지아"), "다이슨": ("dyson",),
    "로보락": ("roborock",), "쿠쿠": ("cuckoo",), "쿠첸": (), "필립스": ("philips",), "브라운": ("braun",), "발뮤다": ("balmuda",),
    "위닉스": ("winix",), "코웨이": ("coway",), "나이키": ("nike",), "아디다스": ("adidas",), "뉴발란스": ("new balance", "뉴발"),
    "노스페이스": ("the north face",), "레노버": ("lenovo",), "ASUS": ("에이수스", "아수스"), "HP": ("에이치피",), "델": ("dell",),
    "로지텍": ("logitech",), "앤커": ("anker",), "스탠리": ("stanley",), "정관장": (), "종근당": (), "이케아": ("ikea",),
    "네스프레소": ("nespresso",), "드롱기": ("delonghi",), "테팔": ("tefal",), "일리": ("illy",), "오랄비": ("oral-b",),
}

# 선물을 받는 사람 → 흔히 고르는 상품 유형(검색어). 상품을 지어내는 것이 아니라 '무엇을 찾을지' 고르는 선택지다.
GIFT_IDEAS: dict[str, tuple[str, ...]] = {
    "부모님": ("안마기", "홍삼", "영양제", "전기장판", "과일 선물세트"),
    "어머니": ("안마기", "핸드크림", "스킨케어 세트", "영양제", "목도리"),
    "아버지": ("안마기", "면도기", "지갑", "홍삼", "영양제"),
    "할머니": ("전기장판", "안마기", "홍삼", "목도리"),
    "할아버지": ("전기장판", "안마기", "홍삼", "모자"),
    "여자친구": ("향수", "핸드크림", "무드등", "지갑", "무선 이어폰"),
    "남자친구": ("향수", "지갑", "무선 이어폰", "스마트워치", "면도기"),
    "친구": ("텀블러", "디퓨저", "핸드크림", "무드등", "보조배터리"),
    "아이": ("장난감", "보드게임", "백팩", "운동화"),
    "아기": ("장난감", "기저귀", "수건"),
    "선생님": ("차 선물세트", "핸드크림", "텀블러", "만년필"),
    "직장 동료": ("텀블러", "핸드크림", "커피 원두", "디퓨저"),
    "집들이 선물": ("디퓨저", "수건", "무드등", "커피 원두", "텀블러"),
    "": ("텀블러", "디퓨저", "핸드크림", "무선 이어폰", "영양제"),
}

TARGETS: dict[str, str] = {
    "부모님": "부모님", "엄마": "어머니", "어머니": "어머니", "어머님": "어머니", "아빠": "아버지", "아버지": "아버지", "아버님": "아버지",
    "할머니": "할머니", "할아버지": "할아버지", "여자친구": "여자친구", "여친": "여자친구", "아내": "여자친구", "와이프": "여자친구",
    "남자친구": "남자친구", "남친": "남자친구", "남편": "남자친구", "친구": "친구", "아이": "아이", "아들": "아이", "딸": "아이",
    "조카": "아이", "초등학생": "아이", "아기": "아기", "선생님": "선생님", "동료": "직장 동료", "상사": "직장 동료", "팀장님": "직장 동료",
}

# 줄임말·다른 표기: 이 표현은 공급처 검색 전에 대표 검색어로 바꾼다(그 밖의 별칭은 사용자가 쓴 말을 그대로 검색한다)
SLANG = {squash_ for squash_ in (
    "로청", "공청기", "놋북", "랩탑", "랩톱", "laptop", "블투이어폰", "이어버즈", "코드리스이어폰", "tws", "전자렌지", "렌지",
    "썬크림", "티비", "텔레비전", "핸드폰", "써큘레이터", "디카", "파워뱅크", "매직기", "마사지기", "퍼퓸", "타올", "아령",
)}

_SMALLTALK = re.compile(
    r"^(안녕|하이|ㅎㅇ|hello|hi)\b|날씨|몇\s*시|누구(야|니|세요)|이름이\s*뭐|뭐\s*해|심심|고마워|감사합니다|사랑해|농담|노래\s*불러|"
    r"번역해|코드\s*짜|숙제|뉴스|주식|환율|맛집|영화\s*추천|드라마\s*추천", re.I)

_HANGUL_BASE, _CHO, _JUNG, _JONG = 0xAC00, 588, 28, 28


def squash(text: str) -> str:
    """비교용 정규화: 소문자, 공백·기호 제거."""
    return re.sub(r"[^0-9a-z가-힣]", "", text.lower())


def jamo(text: str) -> str:
    """한글을 자모 단위로 풀어 오타 비교에 쓴다. '이어폰' → 'ㅇㅣ.ㅇㅓ.ㅍㅗㄴ' 같은 형태의 코드열."""
    out = []
    for ch in text:
        code = ord(ch) - _HANGUL_BASE
        if 0 <= code < 11172:
            out += [chr(0x1100 + code // _CHO), chr(0x1161 + (code % _CHO) // _JUNG)]
            if code % _JONG:
                out.append(chr(0x11A7 + code % _JONG))
        else:
            out.append(ch)
    return "".join(out)


def _edit_distance_at_most_one(a: str, b: str) -> bool:
    if a == b:
        return True
    if abs(len(a) - len(b)) > 1:
        return False
    i = 0
    while i < min(len(a), len(b)) and a[i] == b[i]:
        i += 1
    if len(a) == len(b):
        return a[i + 1:] == b[i + 1:]
    longer, shorter = (a, b) if len(a) > len(b) else (b, a)
    return longer[i + 1:] == shorter[i:]


@dataclass(frozen=True)
class TypeMatch:
    type: ProductType
    matched: str            # 사용자가 실제로 쓴 표현(공백 없이 정규화된 별칭, 또는 오타 단어 원문)
    corrected: bool         # 오타를 고쳐서 찾았는가
    replacement: str = ""   # corrected 일 때 오타 단어를 바꿀 올바른 단어


_ALIAS_INDEX: list[tuple[str, ProductType]] = sorted(
    ((squash(name), t) for t in PRODUCT_TYPES for name in (t.keyword, *t.aliases)), key=lambda x: -len(x[0]))
# 오타 교정용 단어장: 상품 유형 이름을 이루는 3글자 이상 한글 단어
_VOCABULARY: list[str] = sorted({w for t in PRODUCT_TYPES for name in (t.keyword, *t.aliases) for w in name.split()
                                 if len(w) >= 3 and re.fullmatch(r"[가-힣]+", w)})
_VOCABULARY_JAMO = [(w, jamo(w)) for w in _VOCABULARY]


def _exact_type(text: str) -> TypeMatch | None:
    flat = squash(text)
    for alias, ptype in _ALIAS_INDEX:
        if len(alias) < 2:
            continue
        if alias.isascii() and len(alias) <= 3:
            if re.search(rf"(?<![a-z0-9]){re.escape(alias)}(?![a-z0-9])", text.lower()):
                return TypeMatch(ptype, alias, False)
        elif alias in flat:
            return TypeMatch(ptype, alias, False)
    return None


def find_product_type(text: str) -> TypeMatch | None:
    """문장에서 상품 유형을 찾는다. 가장 긴 별칭이 이긴다('로봇 청소기' > '청소기').

    정확히 맞는 표현이 없으면 한글 단어의 자모 한 개 차이 오타('이어펀' → '이어폰')까지 고쳐서 다시 찾는다.
    """
    exact = _exact_type(text)
    if exact is not None:
        return exact
    for token in re.findall(r"[가-힣]{3,}", text):
        if token in _VOCABULARY:
            continue
        token_j = jamo(token)
        for word, word_j in _VOCABULARY_JAMO:
            if abs(len(word) - len(token)) <= 1 and _edit_distance_at_most_one(token_j, word_j):
                fixed = _exact_type(text.replace(token, word))
                if fixed is not None:
                    return TypeMatch(fixed.type, token, True, word)
    return None


def find_brands(text: str) -> list[str]:
    lowered = text.lower()
    found = []
    for brand, aliases in BRANDS.items():
        for name in (brand, *aliases):
            n = name.lower()
            if n.isascii():
                if re.search(rf"(?<![a-z0-9]){re.escape(n)}(?![a-z0-9])", lowered):
                    found.append(brand)
                    break
            elif n in lowered:
                found.append(brand)
                break
    return found


def brand_names(brand: str) -> tuple[str, ...]:
    return (brand, *BRANDS.get(brand, ()))


def is_smalltalk(text: str) -> bool:
    return bool(_SMALLTALK.search(text.strip()))


def type_for_keyword(keyword: str) -> ProductType | None:
    flat = squash(keyword)
    for alias, ptype in _ALIAS_INDEX:
        if alias == flat:
            return ptype
    match = find_product_type(keyword)
    return match.type if match and not match.corrected else None


def gift_ideas(target: str | None, situation: str | None) -> tuple[str, ...]:
    if situation and situation in GIFT_IDEAS:
        return GIFT_IDEAS[situation]
    return GIFT_IDEAS.get(target or "", GIFT_IDEAS[""])
