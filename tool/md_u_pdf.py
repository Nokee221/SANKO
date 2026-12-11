"""Pravi PDF iz Markdown fajla (izvještaji, popravke), bez dodatnih Python paketa.

Pokretanje iz korijena projekta:  python tool/md_u_pdf.py POPRAVKE_nacin-rada.md
PDF nastaje pored .md fajla, istog imena. Treba Chrome (ili Edge).

Podržano: naslovi (#), tabele, liste (- i 1.), blokovi koda (```), **podebljano**,
`kod`, linija (---) i obični pasusi.
"""

import html
import re
import subprocess
import sys
import tempfile
from pathlib import Path

BROWSERS = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
]

CSS = """
@page { size: A4; margin: 16mm 15mm; }
body { font-family: 'Segoe UI', Arial, sans-serif; font-size: 10.5pt; color: #1b2433; line-height: 1.45; }
h1 { font-size: 20pt; color: #14213d; border-bottom: 3px solid #c9a227; padding-bottom: 4px; }
h2 { font-size: 14pt; color: #14213d; margin-top: 22px; border-bottom: 1px solid #d5d9e0; padding-bottom: 2px; }
h3 { font-size: 12pt; color: #14213d; margin-top: 16px; }
h2, h3 { page-break-after: avoid; }
table { border-collapse: collapse; width: 100%; margin: 8px 0; font-size: 9.5pt; page-break-inside: auto; }
tr { page-break-inside: avoid; }
th, td { border: 1px solid #c8cdd6; padding: 4px 6px; text-align: left; vertical-align: top; }
th { background: #14213d; color: #fff; }
tr:nth-child(even) td { background: #f4f6f9; }
code { font-family: Consolas, monospace; font-size: 9pt; background: #eef1f5; padding: 0 3px; border-radius: 3px; }
pre { background: #eef1f5; padding: 8px 10px; border-radius: 4px; white-space: pre-wrap; page-break-inside: avoid; }
pre code { background: none; padding: 0; }
hr { border: none; border-top: 1px solid #d5d9e0; margin: 18px 0; }
ul, ol { margin: 4px 0 8px 0; padding-left: 22px; }
li { margin: 2px 0; }
p { margin: 6px 0; }
"""


def inline(text: str) -> str:
    parts = re.split(r"(`[^`]+`)", text)
    out = []
    for part in parts:
        if part.startswith("`") and part.endswith("`") and len(part) > 1:
            out.append(f"<code>{html.escape(part[1:-1])}</code>")
        else:
            s = html.escape(part)
            s = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", s)
            s = re.sub(r"(?<!\w)\*(?!\s)(.+?)(?<!\s)\*(?!\w)", r"<em>\1</em>", s)
            out.append(s)
    return "".join(out)


def cells(line: str) -> list[str]:
    return [c.strip() for c in line.strip().strip("|").split("|")]


def convert(md: str) -> str:
    lines = md.splitlines()
    out: list[str] = []
    i = 0
    para: list[str] = []
    lists: list[str] = []  # otvorene liste: 'ul' ili 'ol'

    def flush_para() -> None:
        if para:
            out.append("<p>" + "<br>".join(inline(p) for p in para) + "</p>")
            para.clear()

    def close_lists() -> None:
        while lists:
            out.append(f"</li></{lists.pop()}>")

    while i < len(lines):
        line = lines[i]
        stripped = line.strip()
        if stripped.startswith("```"):
            flush_para()
            close_lists()
            code = []
            i += 1
            while i < len(lines) and not lines[i].strip().startswith("```"):
                code.append(lines[i])
                i += 1
            out.append("<pre><code>" + html.escape("\n".join(code)) + "</code></pre>")
        elif not stripped:
            flush_para()
            close_lists()
        elif m := re.match(r"^(#{1,4})\s+(.*)", stripped):
            flush_para()
            close_lists()
            n = len(m.group(1))
            out.append(f"<h{n}>{inline(m.group(2))}</h{n}>")
        elif re.fullmatch(r"-{3,}", stripped):
            flush_para()
            close_lists()
            out.append("<hr>")
        elif stripped.startswith("|") and i + 1 < len(lines) and re.match(r"^\|[\s:|-]+\|$", lines[i + 1].strip()):
            flush_para()
            close_lists()
            head = cells(stripped)
            out.append("<table><thead><tr>" + "".join(f"<th>{inline(c)}</th>" for c in head) + "</tr></thead><tbody>")
            i += 2
            while i < len(lines) and lines[i].strip().startswith("|"):
                out.append("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in cells(lines[i])) + "</tr>")
                i += 1
            out.append("</tbody></table>")
            continue
        elif m := re.match(r"^(\s*)([-*]|\d+\.)\s+(.*)", line):
            flush_para()
            depth = len(m.group(1)) // 2 + 1
            kind = "ol" if m.group(2)[0].isdigit() else "ul"
            if depth > len(lists):
                while depth > len(lists):
                    out.append(f"<{kind}><li>")
                    lists.append(kind)
            else:
                while depth < len(lists):
                    out.append(f"</li></{lists.pop()}>")
                out.append("</li><li>")
            out.append(inline(m.group(3)))
        elif lists and line.startswith(" "):
            out.append(" " + inline(stripped))
        else:
            close_lists()
            para.append(stripped)
        i += 1
    flush_para()
    close_lists()
    return "\n".join(out)


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit("Upotreba: python tool/md_u_pdf.py FAJL.md")
    src = Path(sys.argv[1]).resolve()
    pdf = src.with_suffix(".pdf")
    body = convert(src.read_text(encoding="utf-8"))
    title = html.escape(src.stem)
    page = f"<!DOCTYPE html><html><head><meta charset='utf-8'><title>{title}</title><style>{CSS}</style></head><body>{body}</body></html>"
    browser = next((b for b in BROWSERS if Path(b).exists()), None)
    if browser is None:
        sys.exit("Nije nađen Chrome ni Edge.")
    with tempfile.TemporaryDirectory() as tmp:
        page_path = Path(tmp) / "stranica.html"
        page_path.write_text(page, encoding="utf-8")
        subprocess.run(
            [
                browser,
                "--headless=new",
                "--disable-gpu",
                "--no-pdf-header-footer",
                f"--user-data-dir={Path(tmp) / 'profil'}",
                f"--print-to-pdf={pdf}",
                page_path.as_uri(),
            ],
            check=True,
            capture_output=True,
            timeout=120,
        )
    print(f"Napravljeno: {pdf}")


if __name__ == "__main__":
    main()
