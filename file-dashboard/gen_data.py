#!/usr/bin/env python3
"""يولّد src/data.ts من entries.json.

كل بند في اللوحة (عنوان، ملخص، فقرات) محفوظ في entries.json، والسكربت ده بيبني
ملف TypeScript اللي اللوحة بتقراه. التعديل بيبقى في entries.json بس، وبعدها:

    python3 file-dashboard/gen_data.py

ولما تضيف بند جديد ضيفه في آخر items، وحدّث head.updated.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "entries.json")
OUT = os.path.join(HERE, "src", "data.ts")


def build(entries):
    out = "/* بيانات لوحة ريدي سايتس: كل بند من سجل المشروع أو من فحص حقيقي. */\n\n"
    out += "export type TabKey = 'doing' | 'done' | 'later' | 'wait';\n\n"
    out += "export type Item = { id: string; tab: TabKey; title: string; summary: string; paras: string[] };\n\n"
    out += "export const head = " + json.dumps(entries["head"], ensure_ascii=False, indent=2) + ";\n\n"
    out += "export const tabs = " + json.dumps(entries["tabs"], ensure_ascii=False, indent=2) + ";\n\n"
    out += "export const items: Item[] = [\n"
    out += "\n".join("  " + json.dumps(it, ensure_ascii=False) + "," for it in entries["items"])
    out += "\n];\n"
    return out


def main():
    with open(SRC, encoding="utf-8") as f:
        entries = json.load(f)
    text = build(entries)
    with open(OUT, "w", encoding="utf-8") as f:
        f.write(text)
    print("wrote %s: %d items, %d bytes" % (OUT, len(entries["items"]), len(text)))


if __name__ == "__main__":
    main()
