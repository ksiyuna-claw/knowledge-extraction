#!/bin/bash
# ═══════════════════════════════════════════════════════════════
# pre_extract_check.sh — 知识萃取机审（v1.5.0 2026-10-28）
# 来源：质量审核审核CalAI案例抓1红3黄，作者02:08拍板三查机审化
# v1.1：修复v1.0内嵌正则换行符被工具链转义导致语法错误的bug，改逐行解析
# v1.2：质量审核第1轮审核整改——R1全量匹配/R2中文断言盲区/Y1损坏JSON红挡/Y2空项目红挡/Y4关联段锚定加固/Y5超长引用黄灯
# v1.3：第2轮整改——R3锚定改标题行/行首严格锚+段终止不退出继续扫
# v1.3.1：终审3红修复（作者09:51批第4轮加审）——段终止回退##级（###子标题不切段）/trigger补找不到/SKILL.md文案同步
# v1.4.0：浅层机审下沉（作者12:43拍板）——新增--card浅层卡片模式：浅层轻量卡交付前必跑，
#         查①浅层无状态机天然跳过，查②③与完整萃取同款（关联段锚定+外部数据标注扫描）；完整萃取模式行为不变
# v1.5.0：机审四查化（作者16:28授权，2026-10-28陈朝歌项目3轮审核全红在机械对账类）——
#         新增查④台账一致性：项目存在confidence-ledger.md时调 gen_ledger.py --check
#         校验台账与状态机映射一致（行数/断号/重复/锚点命中/逐维分布）；脚本缺失降级黄灯不崩
# 用法：bash pre_extract_check.sh <项目目录>          # 完整萃取交付前（原有）
#       bash pre_extract_check.sh --card <卡片路径>    # 浅层轻量卡片交付前（v1.4.0新增）
# 退出码：0=全绿放行 | 1=有红灯（挡住，修完再跑）| 2=路径不存在/参数错误；脚本内部未知异常按黄灯fail-open
# ═══════════════════════════════════════════════════════════════

RED=0
YELLOW=0
WIKI_DIR="${WIKI_DIR:-./wiki}"
CARD_DIRS=("$WIKI_DIR/长效沉淀" "$WIKI_DIR/时效归档")
for card_dir in "${CARD_DIRS[@]}"; do
    if [ ! -d "$card_dir" ] || [ ! -r "$card_dir" ] || [ ! -x "$card_dir" ]; then
        echo "❌ 卡片目录不可访问: $card_dir"
        exit 2
    fi
done

# ── 浅层卡片模式（v1.4.0新增）──
if [ "$1" = "--card" ]; then
    CARD_FILE="$2"
    if [ -z "$CARD_FILE" ] || [ ! -f "$CARD_FILE" ]; then
        echo "❌ 卡片文件不存在: ${CARD_FILE:-（未传路径）}"
        exit 2
    fi
    echo "🔍 知识萃取机审·浅层卡片 · $(basename "$CARD_FILE")"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

    # 查①：浅层卡无状态机，天然跳过
    echo "✅ [查①计数对账] 浅层卡片无extraction_state.json（无状态机），天然跳过"

    # 查②：关联断言（与完整萃取同款：关联段锚定+《》引用反查+否定断言反查）
    RESULT2=$(python3 - "$CARD_FILE" "${CARD_DIRS[@]}" << 'PYEOF'
import re, sys, os
guide = open(sys.argv[1]).read()
files = sorted({name for folder in sys.argv[2:] for name in os.listdir(folder)
                if name.endswith('.md') and os.path.isfile(os.path.join(folder, name))})

# 逐行找「关联」段：从含'关联'的行起，到下一个## 或 --- 行止
# 锚1=markdown标题行（#开头12字内含关联）；锚2=行首「[-*]? 关联知识卡片」
# 段终止不break退出——改in_seg=False继续扫，后面还有真关联段可再捕获
lines = guide.split('\n')
seg_lines, in_seg = [], False
for ln in lines:
    if not in_seg and re.match(r'^\s*#{1,6}\s*[^#\n]{0,12}关联', ln):
        in_seg = True
        continue
    if not in_seg and re.match(r'^\s*[-*]?\s*关联知识卡片', ln):
        in_seg = True
        continue
    if in_seg and (ln.startswith('## ') or ln.strip() == '---'):
        in_seg = False
        continue
    if in_seg:
        seg_lines.append(ln)
seg = '\n'.join(seg_lines)

if not seg.strip():
    print("GREEN|未找到关联段（跳过2a/2b）")
else:
    # 2a：《》引用实证（全量子子串匹配）
    refs = re.findall(r'《([^》]{3,60})》', seg)
    long_refs = seg.count('《') - len(refs)
    missing = []
    for r in set(refs):
        key = re.sub(r'\d{4}-\d{2}-\d{2}-', '', r)
        if not any(key in f for f in files):
            missing.append(r)
    # 2b：否定断言反查（提取断言行全部汉字串(≥2字)+英文串，过滤停用词后逐个反查知识维基）
    claims = [l for l in seg_lines
              if re.search(r'暂无|首个|第一张|尚无|没有.{0,8}相关|不存在|无相关|没找到|找不到', l)]
    hits = []
    def extract_kws(l):
        s = l
        for w in ['暂无','尚无','首个','第一张','没有','相关','知识卡片','卡片','知识','本案例','案例','可迁移','场景','下','已有','所有','其他','和','与','的']:
            s = s.replace(w, ' ')
        kws = set()
        for cn in re.findall(r'[\u4e00-\u9fff]{2,8}', s):
            kws.add(cn)
        for en in re.findall(r'[a-zA-Z][a-zA-Z]{2,}', s):
            if en.lower() not in {'cards','knowledge','workspace'}:
                kws.add(en)
        return kws
    for l in claims:
        for kw in extract_kws(l):
            for f in files:
                if kw.lower() in f.lower():
                    hits.append(f"断言「{l.strip()[:40]}…」但知识维基存在 {f}（关键词{kw}）")
                    break
    if missing:
        print("REDA|" + "、".join(sorted(missing)))
    elif hits:
        print("REDB|" + "；".join(hits[:3]))
    elif refs and len(refs) != len(set(refs)):
        print("YELLOW|存在重复《》引用，人工复核")
    elif not refs and not claims:
        msg = "GREEN|关联段无《》引用、无否定断言"
        if long_refs > 0:
            msg += f"；⚠另有{long_refs}个超长(>60字)《》引用未验证，人工确认"
        print(msg)
    else:
        parts = []
        if refs: parts.append(f"{len(set(refs))}个《》引用全部实证存在")
        if claims: parts.append(f"{len(claims)}条否定断言反查无反证（中文提取+停用词）")
        if long_refs > 0: parts.append(f"⚠另有{long_refs}个超长(>60字)《》引用未验证，人工确认")
        print("GREEN|" + "；".join(parts))
PYEOF
)
    case "$RESULT2" in
        GREEN*) echo "✅ [查②关联断言] ${RESULT2#GREEN|}" ;;
        REDA*)  RED=$((RED+1)); echo "🔴 [查②a] 关联段引用了不存在的卡片：${RESULT2#REDA|}（写前必须grep实证，不许凭印象）" ;;
        REDB*)  RED=$((RED+1)); echo "🔴 [查②b] 否定断言与知识维基事实冲突：${RESULT2#REDB|}（R1反面教材重演）" ;;
        *)      YELLOW=$((YELLOW+1)); echo "⚠️ [查②关联断言] 解析异常（fail-open放行，人工复核）" ;;
    esac

    # 查③：编者补充标注+时间线提示（同完整萃取；浅层卡头部>行/引用>行豁免）
    FLAG_LINES=$(grep -nE '人口|市场规模|GDP|渗透率|约[0-9]+万|约[0-9]+亿' "$CARD_FILE" | grep -vE '编者补充|非视频原文|非源内容|逐字稿|quote|^[0-9]+:[[:space:]]*>' | head -3)
    if [ -n "$FLAG_LINES" ]; then
        YELLOW=$((YELLOW+1))
        echo "⚠️ [查③补充标注] 以下行含外部数据且未见「编者补充」标注，人工确认："
        echo "$FLAG_LINES" | while IFS= read -r l; do echo "    $l"; done
    else
        echo "✅ [查③补充标注] 外部数据行均有来源标注（或无外部数据）"
    fi
    if grep -qE '[0-9]+个月' "$CARD_FILE"; then
        echo "💡 [查③附] 含「N个月」表述——人工核对标题口径vs源时间线（2026-08-21 Y1教训）"
    fi

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    if [ $RED -gt 0 ]; then
        echo "❌ 机审未通过：红灯${RED}个（黄灯${YELLOW}个）。修复重跑；修不动=判错深度 → 升级完整萃取路径并执行质量自检。"
        exit 1
    else
        echo "🟢 机审通过：0红灯，黄灯${YELLOW}个（黄灯=人工复核项，不阻断）。浅层卡可交付。"
        exit 0
    fi
fi

# ── 完整萃取模式（原有逻辑，v1.4.0未改动）──
PROJECT_DIR="${1:-.}"

if [ ! -d "$PROJECT_DIR" ]; then
    echo "❌ 项目目录不存在: $PROJECT_DIR"
    exit 2
fi

# v1.2-Y2：三输入全缺=空壳项目 → 红挡
_ES=$(ls "$PROJECT_DIR"/extraction_state.json 2>/dev/null | head -1)
_GD=$(ls "$PROJECT_DIR"/extraction-guide-*.md "$PROJECT_DIR"/extraction-knowledge-*.md 2>/dev/null | head -1)
if [ -z "$_ES" ] && [ -z "$_GD" ]; then
    echo "❌ 空壳项目：extraction_state.json 和 extraction-*.md 全部缺失，无东西可审"
    exit 1
fi

echo "🔍 知识萃取机审 · $(basename "$PROJECT_DIR")"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# ── 检查①：状态机计数对账（count == len(items)，全维度）──
STATE_FILE=$(ls "$PROJECT_DIR"/extraction_state.json 2>/dev/null | head -1)
if [ -n "$STATE_FILE" ]; then
    RESULT=$(python3 - "$STATE_FILE" << 'PYEOF' 2>/dev/null
import json, sys
try:
    d = json.load(open(sys.argv[1]))
    dims = d.get('dimensions', {})
    bad = [f"{n}: count={v.get('count',0)}≠len(items)={len(v.get('items',[]))}"
           for n, v in dims.items() if v.get('count', 0) != len(v.get('items', []))]
    if bad:
        print("RED|" + "; ".join(bad))
    else:
        print(f"GREEN|全{len(dims)}维度 count==len(items)")
except Exception as e:
    print(f"SCRIPT|{e}")
PYEOF
)
    case "$RESULT" in
        GREEN*) echo "✅ [查①计数对账] ${RESULT#GREEN|}" ;;
        RED*)   RED=$((RED+1)); echo "🔴 [查①计数对账] ${RESULT#RED|}" ;;
        SCRIPT*) RED=$((RED+1)); echo "🔴 [查①计数对账] 状态机JSON损坏：${RESULT#SCRIPT|}（修文件，不许绕过）" ;;
        *)      YELLOW=$((YELLOW+1)); echo "⚠️ [查①计数对账] 脚本解析异常（fail-open放行，人工复核）: $RESULT" ;;
    esac
else
    YELLOW=$((YELLOW+1)); echo "⚠️ [查①计数对账] 无extraction_state.json（浅层卡片无此文件，跳过）"
fi

# ── 检查②：关联段断言实证（R1防线）──
# 2a：《》引用的卡片必须真实存在于知识维基
# 2b：「暂无/首个」否定断言 → 拿断言自身关键词反查知识维基
GUIDE=$(ls "$PROJECT_DIR"/extraction-guide-*.md "$PROJECT_DIR"/extraction-knowledge-*.md 2>/dev/null | head -1)
if [ -n "$GUIDE" ]; then
    RESULT2=$(python3 - "$GUIDE" "${CARD_DIRS[@]}" << 'PYEOF' 2>/dev/null
import re, sys, os
guide = open(sys.argv[1]).read()
files = sorted({name for folder in sys.argv[2:] for name in os.listdir(folder)
                if name.endswith('.md') and os.path.isfile(os.path.join(folder, name))})

# 逐行找「关联」段：从含'关联'的行起，到下一个## 或 --- 行止
# 2b端：关联段锚定（v1.3修复R3：v1.2的宽松锚仍可被正文「以下是本案例的关联知识整理」劫持）
# 锚1=markdown标题行（#开头12字内含关联）；锚2=行首「[-*]? 关联知识卡片」（两种真实格式）
# 段终止不break退出——改in_seg=False继续扫，后面还有真关联段可再捕获
lines = guide.split('\n')
seg_lines, in_seg = [], False
for ln in lines:
    if not in_seg and re.match(r'^\s*#{1,6}\s*[^#\n]{0,12}关联', ln):
        in_seg = True
        continue
    if not in_seg and re.match(r'^\s*[-*]?\s*关联知识卡片', ln):
        in_seg = True
        continue
    if in_seg and (ln.startswith('## ') or ln.strip() == '---'):
        in_seg = False
        continue
    if in_seg:
        seg_lines.append(ln)
seg = '\n'.join(seg_lines)

if not seg.strip():
    print("GREEN|未找到关联段（跳过2a/2b）")
else:
    # 2a：《》引用实证（全量子子串匹配，v1.2修复R1：旧key[:6]可被伪造卡片名骗过）
    refs = re.findall(r'《([^》]{3,60})》', seg)
    # v1.2-Y5：超长(>60字)《》引用正则捕获不到 → 披露而非静默
    long_refs = seg.count('《') - len(refs)
    missing = []
    for r in set(refs):
        key = re.sub(r'\d{4}-\d{2}-\d{2}-', '', r)
        if not any(key in f for f in files):
            missing.append(r)
    # 2b：否定断言反查（v1.2修复R2：旧版只认英文4+字母+7个硬编码中文，中文断言盲区）
    # 现改为：提取断言行全部汉字串(≥2字)+英文串，过滤通用停用词后逐个反查知识维基
    claims = [l for l in seg_lines
              if re.search(r'暂无|首个|第一张|尚无|没有.{0,8}相关|不存在|无相关|没找到|找不到', l)]
    hits = []
    def extract_kws(l):
        # v1.2b：先去噪词再提取（防长串截断吞关键词，如「下暂无情景喜剧相关卡片」）
        s = l
        for w in ['暂无','尚无','首个','第一张','没有','相关','知识卡片','卡片','知识','本案例','案例','可迁移','场景','下','已有','所有','其他','和','与','的']:
            s = s.replace(w, ' ')
        kws = set()
        for cn in re.findall(r'[\u4e00-\u9fff]{2,8}', s):
            kws.add(cn)
        for en in re.findall(r'[a-zA-Z][a-zA-Z]{2,}', s):
            if en.lower() not in {'cards','knowledge','workspace'}:
                kws.add(en)
        return kws
    for l in claims:
        for kw in extract_kws(l):
            for f in files:
                if kw.lower() in f.lower():
                    hits.append(f"断言「{l.strip()[:40]}…」但知识维基存在 {f}（关键词{kw}）")
                    break
    if missing:
        print("REDA|" + "、".join(sorted(missing)))
    elif hits:
        print("REDB|" + "；".join(hits[:3]))
    elif refs and len(refs) != len(set(refs)):
        print("YELLOW|存在重复《》引用，人工复核")
    elif not refs and not claims:
        msg = "GREEN|关联段无《》引用、无否定断言"
        if long_refs > 0:
            msg += f"；⚠另有{long_refs}个超长(>60字)《》引用未验证，人工确认"
        print(msg)
    else:
        parts = []
        if refs: parts.append(f"{len(set(refs))}个《》引用全部实证存在")
        if claims: parts.append(f"{len(claims)}条否定断言反查无反证（中文提取+停用词v1.2）")
        if long_refs > 0: parts.append(f"⚠另有{long_refs}个超长(>60字)《》引用未验证，人工确认")
        print("GREEN|" + "；".join(parts))
PYEOF
)
    case "$RESULT2" in
        GREEN*) echo "✅ [查②关联断言] ${RESULT2#GREEN|}" ;;
        REDA*)  RED=$((RED+1)); echo "🔴 [查②a] 关联段引用了不存在的卡片：${RESULT2#REDA|}（写前必须grep实证，不许凭印象）" ;;
        REDB*)  RED=$((RED+1)); echo "🔴 [查②b] 否定断言与知识维基事实冲突：${RESULT2#REDB|}（R1反面教材重演）" ;;
        *)      YELLOW=$((YELLOW+1)); echo "⚠️ [查②关联断言] 解析异常（fail-open放行，人工复核）" ;;
    esac
else
    YELLOW=$((YELLOW+1)); echo "⚠️ [查②关联断言] 未找到extraction-*.md（项目不完整？）"
fi

# ── 检查③：编者补充标注 + 时间线对账提示 ──
if [ -n "$GUIDE" ]; then
    FLAG_LINES=$(grep -nE '人口|市场规模|GDP|渗透率|约[0-9]+万|约[0-9]+亿' "$GUIDE" | grep -vE '编者补充|非视频原文|非源内容|逐字稿|quote' | head -3)
    if [ -n "$FLAG_LINES" ]; then
        YELLOW=$((YELLOW+1))
        echo "⚠️ [查③补充标注] 以下行含外部数据且未见「编者补充」标注，人工确认："
        echo "$FLAG_LINES" | while IFS= read -r l; do echo "    $l"; done
    else
        echo "✅ [查③补充标注] 外部数据行均有来源标注（或无外部数据）"
    fi
    if grep -qE '[0-9]+个月' "$GUIDE"; then
        echo "💡 [查③附] 含「N个月」表述——人工核对标题口径vs逐字稿时间线（2026-08-21 Y1教训）"
    fi
else
    YELLOW=$((YELLOW+1)); echo "⚠️ [查③补充标注] 无guide文件，跳过"
fi

# ── 检查④：台账一致性（v1.5.0新增；confidence-ledger.md存在时才跑）──
GEN_LEDGER="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/gen_ledger.py"
if [ -f "$PROJECT_DIR/confidence-ledger.md" ] && [ -f "$STATE_FILE" ]; then
    if [ -f "$GEN_LEDGER" ]; then
        R4=$(python3 "$GEN_LEDGER" --check "$PROJECT_DIR" 2>&1)
        RC4=$?
        if [ $RC4 -eq 0 ]; then
            echo "✅ [查④台账一致性] $(echo "$R4" | grep '🟢' | head -1 | sed 's/🟢 自检通过：//')"
        else
            RED=$((RED+1))
            echo "🔴 [查④台账一致性] 台账与状态机映射不一致（陈朝歌3轮审核同类红项）："
            echo "$R4" | grep '^🔴' | head -5 | sed 's/^/    /'
            echo "    解药：python3 $GEN_LEDGER $PROJECT_DIR --force 重新生成后重跑本机审；禁止手改台账硬凑"
        fi
    else
        YELLOW=$((YELLOW+1)); echo "⚠️ [查④台账一致性] gen_ledger.py 不存在（$GEN_LEDGER），降级人工复核"
    fi
else
    echo "✅ [查④台账一致性] 无confidence-ledger.md（或无状态机），跳过"
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
if [ $RED -gt 0 ]; then
    echo "❌ 机审未通过：红灯${RED}个（黄灯${YELLOW}个）。修完重跑。"
    exit 1
else
    echo "🟢 机审通过：0红灯，黄灯${YELLOW}个（黄灯=人工复核项，不阻断）。"
    exit 0
fi
