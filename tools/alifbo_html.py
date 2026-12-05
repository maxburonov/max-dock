"""HTML/JS ichidagi o'zbekcha matnni yangi alifboga o'tkazadi; teglar, atributlar, identifikatorlar o'zgarmaydi."""
import re, sys
sys.path.insert(0, "/home/claude/tools")
from yangi_alifbo import convert
ATTR = re.compile(r'(placeholder|aria-label|title)=(\\?")(.*?)(\2)')
def conv_markup(h):
    # faqat teglar orasidagi matn + ko'rinadigan atributlar
    parts = re.split(r"(<[^<>]*>)", h)
    out = []
    for p in parts:
        if p.startswith("<") and p.endswith(">"):
            out.append(ATTR.sub(lambda m: m.group(1) + "=" + m.group(2) + convert(m.group(3)) + m.group(4), p))
        else:
            out.append(convert(p))
    return "".join(out)
def conv_lit(m):
    q, body = m.group(1), m.group(2)
    raw = body.replace("\\'", "'")
    if "<" not in raw and ">" not in raw:
        if re.fullmatch(r"[\w\-#.:/\[\]=,*()+ ]*", raw) and " " not in raw.strip() and not raw[:1].isupper() and "'" not in raw:
            return m.group(0)                    # identifikator / id / klass
        if re.search(r"[{};]|=>|\bvar\(|://|^/", raw):  # CSS/JS kodi, URL
            return m.group(0)
        new = convert(raw)
    else:
        if not re.search(r">[^<]*[A-Za-z]{2}", raw + ">") and not ATTR.search(raw) and not re.match(r"[^<]*[A-Za-z]{2}", raw):
            return m.group(0)
        new = conv_markup(raw)
    if q == "'": new = new.replace("'", "\\'")
    return q + new + q
def conv_script(js):
    return re.sub(r"(['\"])((?:\\.|(?!\1)[^\\\n])*)\1", conv_lit, js)
def run(s):
    parts = re.split(r"(<script>.*?</script>|<style>.*?</style>)", s, flags=re.S)
    out = []
    for p in parts:
        if p.startswith("<script>"): out.append("<script>" + conv_script(p[8:-9]) + "</script>")
        elif p.startswith("<style>"): out.append(p)
        else: out.append(conv_markup(p))
    return "".join(out)
if __name__ == "__main__":
    s = open(sys.argv[2], encoding="utf-8").read(); r = run(s)
    if sys.argv[1] == "diff":
        for a, b in zip(s.split("\n"), r.split("\n")):
            if a != b:
                for w in sorted(set(re.findall(r"[\w'ʼöğşçÖĞŞÇ\-]+", b)) - set(re.findall(r"[\w'ʼ\-]+", a))): print(w)
    else:
        open(sys.argv[2], "w", encoding="utf-8").write(r)
