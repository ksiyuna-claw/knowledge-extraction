# 🧠 知识萃取 Skill（7-Dimension Knowledge Extraction）

> **[中文](README.md) | [English](README_EN.md)**

让 AI Agent 从**抖音/YouTube 视频、播客、长访谈、课程或电子书**中自动提炼可执行实操指南与结构化知识框架的完整技能包（v4）。

---

## ✨ 核心特性

- **自动深度判断**：
  - **浅层内容**（单条短视频/轻观点）→ 自动输出精炼「轻量知识卡片」，不注水；
  - **深层内容**（书籍/长访谈/体系课/高密度干货）→ 自动走完整 **7 维度知识萃取**，先出骨架再分批精炼。
- **反幻觉机审闸门**（`scripts/pre_extract_check.sh` + `scripts/gen_ledger.py`）：
  - 自动核对提取条目数量与台账一致；
  - 校验关联知识卡片的引用真实性，杜绝凭印象编造「无相关卡片」；
  - 强制区分原文事实与编者补充。

---

## 🚀 快速安装与使用

```bash
git clone https://github.com/ksiyuna-claw/knowledge-extraction.git ~/.agents/skills/knowledge-extraction
```

安装后直接对你的 AI Agent 说：
- 「学习一下这个视频：<链接>」
- 「深度萃取这本书的核心实操方法：<书名或文件>」

详见 [SKILL.md](SKILL.md)。

---

## 👤 关于作者

由 **匡思禹** 维护与开源。
- 📺 抖音：**[匡思禹聊IP](https://www.douyin.com/user/MS4wLjABAAAAUfMmi-qPvPHyMp74QJRtrBR0QF5lkExKPctqvzhFf0k)**（抖音号 `1757785169`）
- 🌐 个人主页：**[kuangsiyu.com](https://kuangsiyu.com)**
- 🦐 更多开源项目：**[github.com/ksiyuna-claw](https://github.com/ksiyuna-claw)**

## 📄 License

[MIT License](LICENSE)
