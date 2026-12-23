#!/usr/bin/env python3
# Собирает kaskad-paste.txt из kaskad.s: текст, который вставляют в Терминал,
# чтобы игра скомпилировалась и запустилась. Комментарии и отступы убраны.
import os, re

os.chdir(os.path.dirname(os.path.abspath(__file__)))
END = "KASKAD_END"
lines = []
for line in open("kaskad.s", encoding="utf-8"):
    line = line.split("//")[0].strip()      # в строках игры «//» не встречается
    line = re.sub(r"^((?:\w+:\s+)?[\w.]+)\s+", r"\1 ", line)
    if line:
        lines.append(line)
assert END not in lines
text = (f"cat > /tmp/kaskad.s <<'{END}'\n" + "\n".join(lines) + f"\n{END}\n"
        "clang -o /tmp/kaskad /tmp/kaskad.s && clear && /tmp/kaskad\n")
open("kaskad-paste.txt", "w", encoding="utf-8").write(text)
print(f"kaskad-paste.txt: {len(text.encode())} байт")
