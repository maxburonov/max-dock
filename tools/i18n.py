#!/usr/bin/env python3
"""T("uz","en","ru") chaqiruvlaridan inglizcha andozalarni yig'adi va tarjima jadvalini Swift faylga yozadi.

  python3 i18n.py extract <src_dir> > en.json       — {andoza: ""} ro'yxati ({0},{1} — o'zgaruvchan qismlar)
  python3 i18n.py build <src_dir> <tr_dir> <out.swift> — tr_dir/<lang>.json -> Translations.swift
"""
import json, os, re, sys

LIT = r'"((?:[^"\\\n]|\\.)*)"'
TCALL = re.compile(r'\bT\(\s*' + LIT + r'\s*,\s*' + LIT + r'\s*,\s*' + LIT + r'\s*\)', re.S)

def template(swift_lit):
    """Swift literal ichini andozaga: \\(...) -> {n}, escape'larni ochadi."""
    out, i, n = [], 0, 0
    while i < len(swift_lit):
        c = swift_lit[i]
        if c == "\\" and i + 1 < len(swift_lit):
            nx = swift_lit[i + 1]
            if nx == "(":
                depth, j = 1, i + 2
                while j < len(swift_lit) and depth:
                    if swift_lit[j] == "(": depth += 1
                    elif swift_lit[j] == ")": depth -= 1
                    elif swift_lit[j] == '"':
                        j += 1
                        while j < len(swift_lit) and swift_lit[j] != '"':
                            j += 2 if swift_lit[j] == "\\" else 1
                    j += 1
                out.append("{%d}" % n); n += 1; i = j; continue
            out.append({"n": "\n", "t": "\t", '"': '"', "\\": "\\", "'": "'"}.get(nx, nx)); i += 2; continue
        out.append(c); i += 1
    return "".join(out)

def collect(src):
    found = {}
    for root, _, files in os.walk(src):
        for f in files:
            if not f.endswith(".swift") or f == "Translations.swift": continue
            s = open(os.path.join(root, f), encoding="utf-8").read()
            for m in TCALL.finditer(s):
                t = template(m.group(2))
                if t.strip(): found.setdefault(t, m.group(3))
    return found

if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "extract":
        found = collect(sys.argv[2])
        print(json.dumps({k: "" for k in sorted(found)}, ensure_ascii=False, indent=0))
    elif cmd == "build":
        src, trdir, out = sys.argv[2], sys.argv[3], sys.argv[4]
        keys = set(collect(src))
        lines = ["// Avtomatik yaratiladi: tools/i18n.py — qo'lda tahrirlamang", "enum TranslationData {",
                 "    static let json: [String: String] = ["]
        for f in sorted(os.listdir(trdir)):
            if not f.endswith(".json"): continue
            lang = f[:-5]
            tr = json.load(open(os.path.join(trdir, f), encoding="utf-8"))
            tr = {k: v for k, v in tr.items() if k in keys and v}
            missing = keys - set(tr)
            print(f"{lang}: {len(tr)}/{len(keys)}" + (f"  (yo'q: {len(missing)})" if missing else ""), file=sys.stderr)
            blob = json.dumps(tr, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
            assert '"#' not in blob
            lines.append(f'        "{lang}": #"{blob}"#,')
        lines += ["    ]", "}", ""]
        open(out, "w", encoding="utf-8").write("\n".join(lines))
