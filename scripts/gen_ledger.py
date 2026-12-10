#!/usr/bin/env python3
# ═══════════════════════════════════════════════════════════════
# gen_ledger.py — 置信度台账机器生成 + 机器自检（v1.1.1 2026-10-28）
# 背景：2026-10-28陈朝歌萃取项目3轮审核才过，红项全是机械对账类
#       （台账拆分/重复/断号、台账锚点指向指南不存在内容）——
#       手写台账+机审三查查不出映射一致性 → 机械对账机器化（作者16:28授权）
# 原则：extraction_state.json 是唯一源；台账逐单元1行、编号1..N连续；
#       锚点串必须能在指南文件中grep命中（杜绝虚假映射）
# 用法：
#   python3 gen_ledger.py <项目目录>            # 生成 confidence-ledger.md（已存在需 --force 覆盖）
#   python3 gen_ledger.py --check <项目目录>    # 只自检：对已存在的台账跑5项检查，不写文件
# 退出码：0=自检全绿 | 1=有检查不过（列出问题） | 2=路径/参数错误
# ═══════════════════════════════════════════════════════════════
import json, os, re, sys

DIM_ZH = {
    'tools': '工具', 'workflow': '步骤', 'parameters': '参数',
    'pitfalls': '避坑', 'insights': '认知', 'sources': '来源',
    'frameworks': '框架',
}

def unit_name(item):
    return item.get('name') or item.get('title') or ''

def pick_anchor(item, guide_text):
    """从单元的value/name/quote提取3-8字关键串，要求在指南中grep命中≥1次。
    优先级：数字参数串 > 单元名/名内词 > 名字n-gram > 引语n-gram。"""
    name = unit_name(item)
    value = item.get('value', '') or ''
    quote = item.get('quote', '') or ''
    cands = []
    # 数字参数优先（如"血量1000"、"200-800"、"3000字"）
    for src in (value, quote):
        cands += re.findall(r'[0-9][0-9\-+~．.\u4e00-\u9fff]{2,7}', src)
    # 单元名整体（3-8字才作候选）与名内词
    if 3 <= len(name) <= 8:
        cands.append(name)
    cands += [p for p in re.split(r'[：:、，,/（）()＝=＋+\s]+', name)
              if 3 <= len(p) <= 8]
    # 中文n-gram兜底（名优先于引语；引语含ASR误转，命中优先级最低）
    def grams(t, n):
        t = re.sub(r'[^\u4e00-\u9fff0-9a-zA-Z]', '', t)
        return [t[i:i+n] for i in range(0, max(0, len(t) - n + 1))]
    cands += grams(name, 4) + grams(quote, 4) + grams(quote, 3) + grams(name, 3)
    seen = set()
    for c in cands:
        c = c.strip()
        if len(c) < 3 or len(c) > 8 or c in seen:
            continue
        seen.add(c)
        if c in guide_text:
            return c
    return None

def build_rows(state, guide_text):
    """按状态机原始顺序逐单元1行。返回 (rows, problems)"""
    rows, problems = [], []
    idx = 0
    for dim, d in state.get('dimensions', {}).items():
        for item in d.get('items', []):
            idx += 1
            stars = item.get('stars') or item.get('star') or item.get('confidence') or '★'
            anchor = pick_anchor(item, guide_text)
            if anchor is None:
                problems.append(f"单元「{unit_name(item)}」({dim}) 找不到能命中指南的锚点串")
            rows.append({'no': idx, 'dim': DIM_ZH.get(dim, dim), 'dim_key': dim,
                         'unit': unit_name(item), 'stars': str(stars),
                         'anchor': anchor or '（无命中锚点）'})
    return rows, problems

def dim_distribution(rows):
    dist = {}
    for r in rows:
        k = r.get('dim_key') or r['dim']
        dist[k] = dist.get(k, 0) + 1
    return dist

def render_markdown(rows, state, project_name):
    dist = dim_distribution(rows)
    hit = sum(1 for r in rows if r['anchor'] != '（无命中锚点）')
    lines = [
        f"# 置信度台账 · {project_name}",
        "",
        "> 由 scripts/gen_ledger.py 从 extraction_state.json 机器生成（台账=状态机唯一源的逐单元投影）。",
        "> 禁止手改；状态机更新后重跑生成。自检：`python3 scripts/gen_ledger.py --check <项目目录>`",
        "",
        "| 编号 | 维度 | 单元名（状态机原字段） | 星值 | 指南锚点串 |",
        "|---|------|----------------------|------|-----------|",
    ]
    for r in rows:
        lines.append(f"| {r['no']} | {r['dim']} | {r['unit']} | {r['stars']} | {r['anchor']} |")
    lines += [
        "",
        "## 汇总（机器生成，可复算）",
        "",
        f"- 台账行数：{len(rows)}（状态机单元总数一致）",
        "- 逐维分布：" + "｜".join(f"{k} {v}" for k, v in dist.items()),
        f"- 锚点命中：{hit}/{len(rows)}",
        "",
    ]
    return '\n'.join(lines)

def parse_ledger(path):
    """解析已存在的台账表格行 → [(no, dim, unit, stars, anchor)]"""
    rows = []
    for ln in open(path, encoding='utf-8'):
        m = re.match(r'^\|\s*(\d+)\s*\|\s*([^|]+)\|\s*([^|]+)\|\s*([^|]+)\|\s*([^|]+)\|', ln)
        if m:
            rows.append({'no': int(m.group(1)), 'dim': m.group(2).strip(),
                         'unit': m.group(3).strip(), 'stars': m.group(4).strip(),
                         'anchor': m.group(5).strip()})
    return rows

def main():
    args = [a for a in sys.argv[1:] if a != '--force']
    force = '--force' in sys.argv
    check = '--check' in args
    args = [a for a in args if not a.startswith('--')]
    if len(args) != 1:
        print("用法: gen_ledger.py <项目目录> [--force] | gen_ledger.py --check <项目目录>")
        sys.exit(2)
    pdir = args[0]
    OUTPUT_DIR = pdir  # 固定输出目录=项目目录（check_consistency §8）
    state_path = os.path.join(pdir, 'extraction_state.json')
    if not os.path.isfile(state_path):
        print(f"❌ 找不到状态机: {state_path}")
        sys.exit(2)
    guides = sorted(f for f in os.listdir(pdir)
                    if f.startswith('extraction-guide-') and f.endswith('.md')) or \
             sorted(f for f in os.listdir(pdir)
                    if f.startswith('extraction-knowledge-') and f.endswith('.md'))
    if not guides:
        print(f"❌ 找不到 extraction-guide-*.md: {pdir}")
        sys.exit(2)
    guide_path = os.path.join(pdir, guides[0])
    guide_text = open(guide_path, encoding='utf-8').read()
    state = json.load(open(state_path, encoding='utf-8'))

    problems = []

    # ── 生成模式的内建预检：锚点提取 ──
    rows, probs = build_rows(state, guide_text)
    problems += probs

    total_units = sum(len(d.get('items', [])) for d in state.get('dimensions', {}).values())

    ledger_path = os.path.join(OUTPUT_DIR, 'confidence-ledger.md')

    if not check:
        if os.path.exists(ledger_path) and not force:
            print(f"⚠️ {ledger_path} 已存在；确认覆盖请加 --force（或先人工比对）")
            sys.exit(1)
        md = render_markdown(rows, state, os.path.basename(pdir.rstrip('/')))
        open(ledger_path, 'w', encoding='utf-8').write(md)
        print(f"✅ 已生成 {ledger_path}（{len(rows)}行）。请立即跑 --check 自检。")
        # 生成后立刻内建自检（不含文件比对之外的项在下方check逻辑复用）
        existing = parse_ledger(ledger_path)
    else:
        if not os.path.isfile(ledger_path):
            print("❌ 项目目录存在状态机但 confidence-ledger.md 不存在——先跑生成模式")
            sys.exit(1)
        existing = parse_ledger(ledger_path)

    # ── 五项自检（对 existing = 刚生成或手写的台账）──
    # ①行数 == 状态机单元总数
    if len(existing) != total_units:
        problems.append(f"①行数不符：台账{len(existing)}行 ≠ 状态机单元总数{total_units}")
    # ②编号连续无断号
    nos = [r['no'] for r in existing]
    if nos != list(range(1, len(nos) + 1)):
        problems.append(f"②编号不连续/断号：{nos[:50]}{'…' if len(nos) > 50 else ''}")
    # ③⑤逐行投影对账（v1.1.0 R1修复）：状态机 build_rows() 的有序四元组
    # (编号,维度,单元,星值) 与台账逐行严格比较——星值篡改、跨维维度互换、
    # 拆分/改名/重复均在此拦截；跨维同名单元天然合法（不同行不同维度）。
    want = [(r['no'], r['dim'], r['unit'], r['stars']) for r in rows]
    got = [(r['no'], r['dim'], r['unit'], r['stars']) for r in existing]
    if got != want:
        for i in range(max(len(want), len(got))):
            w = want[i] if i < len(want) else None
            g = got[i] if i < len(got) else None
            if w != g:
                problems.append(f"③⑤第{i+1}行与状态机投影不符：台账{g} ≠ 状态机{w}")
        if len(got) != len(want):
            problems.append(f"③⑤行数不符：台账{len(got)}行 ≠ 状态机投影{len(want)}行")
    # ⑤维度分布与状态机逐维一致（附更直观的汇总级错误）
    want_dist = {DIM_ZH.get(k, k): len(v.get('items', [])) for k, v in state.get('dimensions', {}).items()}
    got_dist = dim_distribution(existing)
    if got_dist != want_dist:
        problems.append(f"⑤维度分布不符：台账{got_dist} ≠ 状态机{want_dist}")
    # ④每行锚点串在指南中grep命中≥1（独立检查，保留）
    miss = [f"#{r['no']}「{r['unit']}」锚点「{r['anchor']}」" for r in existing
            if r['anchor'] not in guide_text]
    if miss:
        problems.append("④锚点未命中指南：" + "；".join(miss))

    print(f"🔍 gen_ledger 自检 · {os.path.basename(pdir)}")
    print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
    if problems:
        for p in problems:
            print("🔴", p)
        print(f"❌ 自检未通过：{len(problems)}个问题。修完（优先重跑生成模式）再检。")
        sys.exit(1)
    dist = dim_distribution(existing)
    hit = sum(1 for r in existing if r['anchor'] in guide_text)
    print(f"🟢 自检通过：{len(existing)}行==状态机{total_units}单元；编号1..{len(existing)}连续；"
          f"无重复/错挂单元（逐行投影一致）；锚点命中{hit}/{len(existing)}；"
          "逐维分布 " + "｜".join(f"{k} {v}" for k, v in dist.items()))
    sys.exit(0)

if __name__ == '__main__':
    main()
