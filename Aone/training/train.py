"""AONE 미니 모델 학습.

한국어 일상 대화 데이터(songys/Chatbot_data, MIT 라이선스, 질문-답 11,823쌍)로
글자 단위 GPT 를 처음부터 학습시킨다. 사전 학습된 가중치를 쓰지 않는다.

  python3 train.py <ChatbotData.csv> <출력 폴더> [학습 시간(분)]

출력: model.pt (PyTorch), mini.bin (앱에 넣는 가중치), mini-check.json (Swift 구현 검증용)
"""
import csv, json, math, random, struct, sys, time
import torch, torch.nn as nn, torch.nn.functional as F

DATA, OUT = sys.argv[1], sys.argv[2]
MINUTES = float(sys.argv[3]) if len(sys.argv) > 3 else 25
torch.manual_seed(7); random.seed(7)

D, LAYERS, HEADS, CTX = 192, 6, 6, 72
PAD, Q, A, END, UNK = 0, 1, 2, 3, 4

def normalize(text):
    return " ".join(text.strip().lower().split())

rows = [(normalize(r[0]), normalize(r[1])) for r in list(csv.reader(open(DATA, encoding="utf8")))[1:]]
rows = [(q, a) for q, a in rows if q and a and len(q) + len(a) + 3 <= CTX]
counts = {}
for q, a in rows:
    for ch in q + a: counts[ch] = counts.get(ch, 0) + 1
chars = sorted(ch for ch, n in counts.items() if n >= 2)
vocab = ["<pad>", "<q>", "<a>", "<e>", "<unk>"] + chars
index = {ch: i for i, ch in enumerate(vocab)}
V = len(vocab)

def encode(q, a=None):
    ids = [Q] + [index.get(ch, UNK) for ch in q] + [A]
    if a is not None: ids += [index.get(ch, UNK) for ch in a] + [END]
    return ids

random.shuffle(rows)
n_val = 350
val_rows, train_rows = rows[:n_val], rows[n_val:]
print(f"pairs {len(rows)} train {len(train_rows)} val {len(val_rows)} vocab {V}", flush=True)

def batchify(pairs):
    seqs = [encode(q, a) for q, a in pairs]
    width = max(len(s) for s in seqs)
    x = torch.full((len(seqs), width), PAD, dtype=torch.long)
    w = torch.zeros((len(seqs), width))
    for i, s in enumerate(seqs):
        x[i, :len(s)] = torch.tensor(s)
        split = s.index(A)
        w[i, :split + 1] = 0.3          # 질문 부분도 배운다 (낯선 질문을 가려내는 데 쓴다)
        w[i, split + 1:len(s)] = 1.0    # 답 부분
    return x, w

class Block(nn.Module):
    def __init__(self):
        super().__init__()
        self.ln1, self.ln2 = nn.LayerNorm(D), nn.LayerNorm(D)
        self.qkv, self.proj = nn.Linear(D, 3 * D), nn.Linear(D, D)
        self.fc, self.out = nn.Linear(D, 4 * D), nn.Linear(4 * D, D)
        self.drop = nn.Dropout(0.1)
    def forward(self, x):
        B, T, _ = x.shape
        q, k, v = self.qkv(self.ln1(x)).split(D, dim=2)
        shape = lambda t: t.view(B, T, HEADS, D // HEADS).transpose(1, 2)
        y = F.scaled_dot_product_attention(shape(q), shape(k), shape(v), is_causal=True, dropout_p=0.1 if self.training else 0.0)
        x = x + self.drop(self.proj(y.transpose(1, 2).reshape(B, T, D)))
        return x + self.drop(self.out(F.gelu(self.fc(self.ln2(x)), approximate="tanh")))

class Mini(nn.Module):
    def __init__(self):
        super().__init__()
        self.tok, self.pos = nn.Embedding(V, D), nn.Embedding(CTX, D)
        self.blocks = nn.ModuleList(Block() for _ in range(LAYERS))
        self.ln = nn.LayerNorm(D)
        self.drop = nn.Dropout(0.1)
        self.apply(self._init)
    def _init(self, m):
        if isinstance(m, (nn.Linear, nn.Embedding)): nn.init.normal_(m.weight, std=0.02)
        if isinstance(m, nn.Linear): nn.init.zeros_(m.bias)
    def forward(self, x):
        h = self.drop(self.tok(x) + self.pos(torch.arange(x.shape[1])))
        for block in self.blocks: h = block(h)
        return self.ln(h) @ self.tok.weight.T     # 출력층은 글자 임베딩과 같은 가중치

model = Mini()
print("parameters", sum(p.numel() for p in model.parameters()), flush=True)

def loss_of(pairs, answer_only=False):
    x, w = batchify(pairs)
    logits = model(x[:, :-1])
    weight = w[:, 1:]
    if answer_only: weight = (weight == 1.0).float()
    loss = F.cross_entropy(logits.reshape(-1, V), x[:, 1:].reshape(-1), reduction="none").view_as(weight)
    return (loss * weight).sum() / weight.sum()

BATCH = 96
steps_per_epoch = len(train_rows) // BATCH
opt = torch.optim.AdamW(model.parameters(), lr=2e-3, weight_decay=0.05, betas=(0.9, 0.98))
start, best, step, deadline = time.time(), 1e9, 0, time.time() + MINUTES * 60
EPOCHS = 28
TOTAL = EPOCHS * steps_per_epoch
for epoch in range(EPOCHS):
    model.train(); random.shuffle(train_rows); running = 0.0
    for i in range(steps_per_epoch):
        lr = 2e-3 * min(1.0, (step + 1) / 200) * (0.05 + 0.95 * 0.5 * (1 + math.cos(math.pi * min(1.0, step / TOTAL))))
        for g in opt.param_groups: g["lr"] = lr
        loss = loss_of(train_rows[i * BATCH:(i + 1) * BATCH])
        opt.zero_grad(); loss.backward(); nn.utils.clip_grad_norm_(model.parameters(), 1.0); opt.step()
        running += loss.item(); step += 1
    model.eval()
    with torch.no_grad(): val = sum(loss_of(val_rows[i:i + 175], answer_only=True).item() for i in (0, 175)) / 2
    print(f"epoch {epoch + 1} train {running / steps_per_epoch:.3f} val(answer) {val:.3f} {time.time() - start:.0f}s", flush=True)
    if val < best:
        best = val
        torch.save({"state": model.state_dict(), "vocab": vocab}, f"{OUT}/model.pt")
    elif val > best + 0.25 and epoch >= 12:
        print("validation loss rising: stop", flush=True); break
    if time.time() > deadline: print("time limit", flush=True); break

model.load_state_dict(torch.load(f"{OUT}/model.pt")["state"]); model.eval()

@torch.no_grad()
def question_nll(q):
    """질문이 학습 데이터와 얼마나 다른지: 글자당 평균 음의 로그 확률"""
    ids = torch.tensor([encode(q)])
    logp = F.log_softmax(model(ids[:, :-1]), dim=-1)
    return -logp[0, torch.arange(ids.shape[1] - 1), ids[0, 1:]].mean().item()

@torch.no_grad()
def reply(q, limit=48):
    ids = encode(normalize(q))[:CTX - 8]
    out = []
    while len(ids) < CTX and len(out) < limit:
        nxt = int(model(torch.tensor([ids]))[0, -1].argmax())
        if nxt in (END, PAD, Q, A): break
        ids.append(nxt); out.append(nxt)
    return "".join(vocab[i] for i in out)

# ── 앱용 가중치: 16비트 정수로 줄여 저장 (텐서마다 배율 하나)
state = model.state_dict()
names = ["tok.weight", "pos.weight"]
for i in range(LAYERS):
    for part in ("ln1.weight", "ln1.bias", "qkv.weight", "qkv.bias", "proj.weight", "proj.bias", "ln2.weight", "ln2.bias", "fc.weight", "fc.bias", "out.weight", "out.bias"):
        names.append(f"blocks.{i}.{part}")
names += ["ln.weight", "ln.bias"]
header = json.dumps({"vocab": vocab, "d": D, "layers": LAYERS, "heads": HEADS, "context": CTX, "tensors": [[n, list(state[n].shape)] for n in names]}, ensure_ascii=False).encode("utf8")
with open(f"{OUT}/mini.bin", "wb") as f:
    f.write(b"AONE1"); f.write(struct.pack("<I", len(header))); f.write(header)
    for n in names:
        t = state[n].flatten()
        scale = float(t.abs().max()) / 32767.0 or 1.0
        q = torch.round(t / scale).clamp(-32767, 32767).to(torch.int16)
        state[n] = (q.float() * scale).view_as(state[n])     # 줄인 값으로 되돌려 아래 검증에 쓴다
        f.write(struct.pack("<f", scale)); f.write(q.numpy().astype("<i2").tobytes())
model.load_state_dict(state)

seen = [q for q, _ in train_rows[:300]]
unseen = [q for q, _ in val_rows]
odd = ["프랑스의 수도가 어디야?", "오늘 날씨 어때?", "지구에서 달까지 거리는 얼마야", "삼각형의 넓이 구하는 공식 알려줘", "이 문장을 영어로 번역해 줘", "대한민국 초대 대통령은 누구야", "파이썬으로 정렬하는 법", "비트코인 가격 알려줘",
       "광합성이 뭐야", "임진왜란은 몇 년에 일어났어", "자기소개서 써 줘", "물의 끓는점은 몇 도야", "세계에서 가장 높은 산은", "미국 대통령 이름이 뭐야", "피타고라스 정리 설명해 줘", "서울에서 부산까지 몇 km야"]
def stats(xs):
    v = sorted(question_nll(normalize(x)) for x in xs)
    return {"median": v[len(v) // 2], "p90": v[int(len(v) * 0.9)], "p10": v[int(len(v) * 0.1)]}
report = {"best_val": best, "seen": stats(seen), "unseen": stats(unseen), "odd": stats(odd), "odd_each": {x: round(question_nll(normalize(x)), 3) for x in odd}}
samples = ["안녕", "오늘 너무 피곤해", "배고파", "심심해", "뭐 하고 있어?", "시험 망쳤어", "고마워", "잘 자", "친구랑 싸웠어", "너 이름이 뭐야", "주말에 뭐 하지", "기분이 좋아", "우울해", "사랑해"] + odd[:6] + unseen[:8]
checks = [{"q": s, "nll": question_nll(normalize(s)), "reply": reply(s)} for s in samples]
with torch.no_grad():
    ids = encode("안녕")
    logits = model(torch.tensor([ids]))[0, -1]
json.dump({"report": report, "checks": checks, "logits_prompt": "안녕", "logits_head": [round(float(v), 4) for v in logits[:12]]}, open(f"{OUT}/mini-check.json", "w", encoding="utf8"), ensure_ascii=False, indent=1)
print(json.dumps(report, ensure_ascii=False, indent=1))
for c in checks: print(f"{c['nll']:.2f} | {c['q']} → {c['reply']}")
