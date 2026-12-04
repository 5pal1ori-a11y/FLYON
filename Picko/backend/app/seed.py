"""기본 데이터(카테고리·요금제·관리자). 서버 시작 시 비어 있는 항목만 채운다(멱등)."""
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from . import security
from .config import get_settings
from .models import Category, Plan, User, UserPreference


def A(key: str, label: str) -> dict:
    return {"key": key, "label": label}


COMMON = [A("volume", "용량"), A("weight", "무게")]

# (slug, 이름, SF Symbol, 비교 속성, [(하위 slug, 이름, 검색어)])
CATEGORIES = [
    ("digital", "디지털·전자제품", "laptopcomputer", [A("storage", "저장 용량"), A("screen", "화면 크기"), A("weight", "무게"), A("battery", "배터리")],
     [("earphones", "이어폰·헤드폰", "무선 이어폰"), ("laptops", "노트북", "노트북"), ("tablets", "태블릿", "태블릿"), ("smartwatch", "스마트워치", "스마트워치"), ("monitors", "모니터", "모니터"), ("pc-accessories", "키보드·마우스", "무선 키보드")]),
    ("appliances", "가전", "washer", [A("power", "소비 전력"), A("capacity", "용량"), A("weight", "무게")],
     [("robot-vacuum", "로봇청소기", "로봇청소기"), ("air-purifier", "공기청정기", "공기청정기"), ("air-fryer", "에어프라이어", "에어프라이어"), ("vacuum", "무선청소기", "무선청소기"), ("fans", "선풍기·서큘레이터", "서큘레이터")]),
    ("fashion", "패션", "tshirt", [A("size", "사이즈"), A("color", "색상"), A("material", "소재")],
     [("mens", "남성 의류", "남성 티셔츠"), ("womens", "여성 의류", "여성 원피스"), ("shoes", "신발", "운동화"), ("bags", "가방", "백팩")]),
    ("beauty", "뷰티", "sparkles", [A("volume", "용량"), A("count", "수량")],
     [("skincare", "스킨케어", "수분크림"), ("suncare", "선케어", "선크림"), ("makeup", "메이크업", "쿠션 파운데이션"), ("hair", "헤어", "샴푸")]),
    ("food", "식품", "fork.knife", [A("weight", "중량"), A("volume", "용량"), A("count", "수량")],
     [("coffee", "커피·차", "캡슐커피"), ("health", "건강식품", "종합비타민"), ("snacks", "간식", "과자"), ("water", "생수·음료", "생수 2L"),
      ("ramen", "라면·즉석식품", "라면"), ("frozen", "냉동·간편식", "만두"), ("fresh", "두부·김치·반찬", "두부"),
      ("rice", "쌀·잡곡", "쌀"), ("meat", "정육·계란", "닭가슴살"), ("dairy", "우유·유제품", "우유")]),
    ("living", "생활용품", "house", [*COMMON, A("count", "수량")],
     [("laundry", "세제·세탁", "세탁세제"), ("tissue", "화장지·물티슈", "물티슈"), ("kitchen", "주방용품", "프라이팬"), ("bath", "욕실용품", "샤워기 필터")]),
    ("furniture", "가구·인테리어", "sofa", [A("size", "크기"), A("material", "소재"), A("color", "색상")],
     [("chairs", "의자", "사무용 의자"), ("desks", "책상", "컴퓨터 책상"), ("bedding", "침구", "차렵이불"), ("lighting", "조명", "스탠드 조명")]),
    ("sports", "스포츠·레저", "figure.run", [A("size", "사이즈"), A("weight", "무게")],
     [("fitness", "헬스·요가", "요가매트"), ("camping", "캠핑", "캠핑 의자"), ("running", "러닝", "러닝화"), ("bikes", "자전거", "자전거 헬멧")]),
    ("baby-kids", "유아·아동", "figure.and.child.holdinghands", [A("count", "수량"), A("size", "사이즈")],
     [("diapers", "기저귀", "기저귀"), ("toys", "장난감", "블록 장난감"), ("baby-food", "분유·이유식", "분유")]),
    ("pets", "반려동물", "pawprint", [A("weight", "중량"), A("count", "수량")],
     [("dog-food", "강아지 사료", "강아지 사료"), ("cat-food", "고양이 사료", "고양이 사료"), ("pet-supplies", "용품", "고양이 모래")]),
    ("car", "자동차용품", "car", [A("size", "규격")],
     [("car-interior", "실내용품", "차량용 방향제"), ("car-electronics", "차량용 전자기기", "블랙박스"), ("car-care", "세차용품", "세차용품")]),
    ("hobby", "취미·문구", "pencil.and.ruler", [A("count", "수량")],
     [("stationery", "문구", "다이어리"), ("games", "게임", "보드게임"), ("instruments", "악기", "우쿨렐레")]),
    ("etc", "기타", "square.grid.2x2", [], []),
]

PLANS = [
    ("free", "FREE", 0, 20, 30, False, ["기본 AI 상품 검색", "상품 비교", "구매 링크", "관심 상품 저장"], None, 0),
    ("plus", "PLUS", 4900, 100, 200, True, ["AI 검색 사용량 확대", "가격 추적", "가격 알림", "상세 상품 비교", "개인화 추천"], "com.flight.picko.plus.monthly", 1),
    ("pro", "PRO", 9900, 300, 1000, True, ["고급 AI 분석", "심층 상품 비교", "구매 리포트", "고급 가격 이력", "추가 개인화 기능"], "com.flight.picko.pro.monthly", 2),
]


async def run(db: AsyncSession) -> None:
    if not await db.scalar(select(func.count()).select_from(Category)):
        for order, (slug, name, icon, attrs, children) in enumerate(CATEGORIES):
            parent = Category(slug=slug, name=name, icon=icon, compare_attributes=attrs, sort_order=order, search_keyword=None)
            db.add(parent)
            await db.flush()
            for child_order, (child_slug, child_name, keyword) in enumerate(children):
                db.add(Category(parent_id=parent.id, slug=child_slug, name=child_name, search_keyword=keyword,
                                compare_attributes=attrs, sort_order=child_order))
    if not await db.scalar(select(func.count()).select_from(Plan)):
        for code, name, price, daily, wishlist, alerts, features, apple_id, order in PLANS:
            db.add(Plan(code=code, name=name, price_krw=price, daily_ai_searches=daily, max_wishlist=wishlist,
                        price_alerts_enabled=alerts, features=features, apple_product_id=apple_id, sort_order=order))
    settings = get_settings()
    if settings.admin_email and settings.admin_password:
        admin = await db.scalar(select(User).where(User.email == settings.admin_email.lower()))
        if admin is None:
            admin = User(email=settings.admin_email.lower(), password_hash=security.hash_password(settings.admin_password),
                         display_name="관리자", is_admin=True)
            db.add(admin)
            await db.flush()
            db.add(UserPreference(user_id=admin.id))
    await db.commit()
