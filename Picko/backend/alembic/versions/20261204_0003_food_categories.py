"""food subcategories

Revision ID: 0003
Revises: 0002
"""
import sqlalchemy as sa
from alembic import op

revision = '0003'
down_revision = '0002'
branch_labels = None
depends_on = None

# (slug, 이름, 검색어). 이미 있는 slug 는 건드리지 않는다(관리자가 고친 값을 덮어쓰지 않게).
FOOD_CHILDREN = [
    ("ramen", "라면·즉석식품", "라면"), ("frozen", "냉동·간편식", "만두"), ("fresh", "두부·김치·반찬", "두부"),
    ("rice", "쌀·잡곡", "쌀"), ("meat", "정육·계란", "닭가슴살"), ("dairy", "우유·유제품", "우유"),
]


def upgrade() -> None:
    conn = op.get_bind()
    parent = conn.execute(sa.text("select id, compare_attributes from categories where slug = 'food' and parent_id is null")).first()
    if parent is None:  # 새 DB: seed 가 전체 카테고리를 만든다
        return
    order = conn.execute(sa.text("select coalesce(max(sort_order), -1) from categories where parent_id = :p"), {"p": parent.id}).scalar()
    for slug, name, keyword in FOOD_CHILDREN:
        if conn.execute(sa.text("select 1 from categories where slug = :s"), {"s": slug}).first():
            continue
        order += 1
        conn.execute(
            sa.text("insert into categories (parent_id, slug, name, search_keyword, compare_attributes, sort_order, is_active) "
                    "select :p, :s, :n, :k, compare_attributes, :o, true from categories where id = :p"),
            {"p": parent.id, "s": slug, "n": name, "k": keyword, "o": order})
    conn.execute(sa.text("update categories set search_keyword = '과자' where slug = 'snacks' and search_keyword = '견과류'"))


def downgrade() -> None:
    op.get_bind().execute(sa.text("delete from categories where slug in ('ramen', 'frozen', 'fresh', 'rice', 'meat', 'dairy')"))
