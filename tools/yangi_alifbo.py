#!/usr/bin/env python3
"""O'zbek lotin matnini yangi alifboga o'tkazadi (O'RQ-1184, 21.10.2026):
   Oʻ→Ö, Gʻ→Ğ, Sh→Ş, Ch→Ç, tutuq belgisi → ʼ (U+02BC).
   Faqat o'zbekcha so'zlarga tegadi: brendlar, inglizcha so'zlar, kod va \\( ) interpolyatsiyalar o'zgarmaydi.

   python3 yangi_alifbo.py swift <fayl...>   — Swift: T("uz", "en", "ru") ning birinchi qatorini o'zgartiradi
   python3 yangi_alifbo.py text  <fayl...>   — butun fayl (faqat o'zbekcha matnli fayllar uchun)
   python3 yangi_alifbo.py words <fayl...>   — o'zgargan so'zlar ro'yxati (tekshirish uchun)
"""
import re, sys

APOS = "'‘’ʻʼ`"
# O'zgartirilmaydigan so'zlar (kichik harfda)
KEEP = {w.lower() for w in """
Chrome Chromium Machine Launch LaunchAgents LaunchDaemons Shell Flash Push Touch Search Dash Fetch Match Cache Sharp Shazam
Shortcuts Photoshop Bash zsh SSH Sketch Archive Docker Telegram Spotify Shorts Chat-GPT ChatGPT Microsoft Brush Dashboard
English Chinese Shift Fresh Refresh Splash Crash Crashes Shared Shadow Sheets Show Shuffle Cherry Check Checker Chunk Channel
Children Chain Charts Chart Arch Branch Patch Batch Switch Stretch Pitch Sketchup Rich Much Such Each Which Catch Teach Lunch
Shift+Cmd Cmd Ctrl Ishoq Deutsch French Dutch Czech Hebrew Turkish Polish Spanish Swedish Danish Finnish Irish
""".split()}

PREFIX = ("snapshot", "trash", "troubleshoot", "chrome", "chromium", "shell", "flash", "cache", "launch", "machine",
          "shortcut", "photoshop", "dashboard", "shazam", "spotlight", "telegram",
          "ffmpeg", "pkg", "dmg", "jpeg", "jpg", "png", "svg", "mpeg", "ogg", "heic", "webp")

def is_foreign(word):
    w = word.strip()
    core = re.sub(r"[^A-Za-z]", "", w)
    if not core:
        return False
    if w.lower() in KEEP or core.lower() in KEEP:
        return True
    # inglizcha o'zak + o'zbekcha qo'shimcha (snapshotlar, Chrome'da)
    if any(core.lower().startswith(p) for p in PREFIX):
        return True
    # camelCase yoki qisqartma (2+ katta harf)
    if re.search(r"[a-z][A-Z]", core) or (len(core) > 1 and sum(c.isupper() for c in core) >= 2):
        return True
    low = core.lower()
    # o'zbekcha so'zda w, th, ph, "c" (ch'dan tashqari) bo'lmaydi
    if "w" in low or "th" in low or "ph" in low or re.search(r"c(?!h)", low):
        return True
    return False

def conv_word(w):
    if is_foreign(w):
        # brend + o'zbekcha qo'shimcha: Clean'ni → Cleanʼni
        return re.sub(r"[" + APOS + r"](?=[a-zöğşç]+$)", "\u02bc", w)
    a = f"[{APOS}]"
    w = re.sub(r"O" + a, "Ö", w); w = re.sub(r"o" + a, "ö", w)
    w = re.sub(r"G" + a, "Ğ", w); w = re.sub(r"g" + a, "ğ", w)
    w = re.sub(r"SH", "Ş", w); w = re.sub(r"Sh", "Ş", w); w = re.sub(r"sh", "ş", w)
    w = re.sub(r"CH", "Ç", w); w = re.sub(r"Ch", "Ç", w); w = re.sub(r"ch", "ç", w)
    # qolgan tutuq belgisi (ma'lumot, s'h...) — harflar orasida
    w = re.sub(r"(?<=[A-Za-zÖöĞğŞşÇç])[" + APOS + r"](?=[A-Za-zÖöĞğŞşÇç])", "ʼ", w)
    return w

WORD = re.compile(r"[A-Za-z" + APOS + r"]+(?:-[A-Za-z" + APOS + r"]+)*")

def convert(text):
    return WORD.sub(lambda m: conv_word(m.group(0)), text)

def convert_swift_literal(body):
    """String literal ichi: \\( ... ) interpolyatsiya va \\n kabi escapelarga tegmaydi."""
    out, i, buf = [], 0, []
    def flush():
        if buf:
            out.append(convert("".join(buf))); buf.clear()
    while i < len(body):
        c = body[i]
        if c == "\\" and i + 1 < len(body):
            flush()
            if body[i + 1] == "(":
                depth, j = 1, i + 2
                while j < len(body) and depth:
                    if body[j] == "(": depth += 1
                    elif body[j] == ")": depth -= 1
                    elif body[j] == '"':  # ichki string
                        j += 1
                        while j < len(body) and body[j] != '"':
                            j += 2 if body[j] == "\\" else 1
                    j += 1
                out.append(body[i:j]); i = j; continue
            out.append(body[i:i + 2]); i += 2; continue
        buf.append(c); i += 1
    flush()
    return "".join(out)

LIT = r'"((?:[^"\\\n]|\\.)*)"'
TCALL = re.compile(r'\bT\(\s*' + LIT)

def convert_swift(src):
    return TCALL.sub(lambda m: m.group(0)[: m.start(1) - m.start(0)] + convert_swift_literal(m.group(1)) + '"', src)

if __name__ == "__main__":
    mode, files = sys.argv[1], sys.argv[2:]
    seen = {}
    for f in files:
        s = open(f, encoding="utf-8").read()
        n = convert_swift(s) if mode in ("swift", "words") else convert(s)
        if mode == "words":
            for m in TCALL.finditer(s):
                for w in WORD.findall(m.group(1)):
                    c = conv_word(w)
                    if c != w: seen[w] = c
        elif n != s:
            open(f, "w", encoding="utf-8").write(n)
            print("✓", f)
    if mode == "words":
        for k in sorted(seen, key=str.lower): print(f"{k} → {seen[k]}")
