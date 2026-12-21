import shutil
import subprocess
from pathlib import Path
from urllib.parse import unquote
from lxml import html as lhtml

# Paths
html_in = Path("co-evolution of market structure and product architecture _ Industrial and Corporate Change _ Oxford Academic.html")
html_clean = Path("cleaned.html")
md_out = Path("paper.md")
fig_dir = Path("figures")
fig_dir.mkdir(exist_ok=True)

# Parse HTML
doc = lhtml.fromstring(html_in.read_text(encoding="utf-8", errors="replace"))
title = doc.xpath("//h1[contains(@class, 'article-title-main')]")
authors = doc.xpath("//div[contains(@class, 'al-authors-list')]//a[contains(@class, 'linked-name')]")
body = doc.xpath("//div[contains(@class, 'widget-ArticleFulltext')]")[0]

# Remove Oxford Academic UI clutter
junk_xpaths = [
    ".//div[contains(@class, 'fig-orig')]",
    ".//div[contains(@class, 'reveal-modal')]",
    ".//span[contains(@class, 'ref-link-out')]",
    ".//a[text()='Google Scholar' or text()='Crossref' or text()='Search ADS' or text()='WorldCat']",
    ".//script", ".//style", ".//noscript"
]
for xp in junk_xpaths:
    for el in body.xpath(xp):
        el.drop_tree()

# Replace MathJax 3 wrappers with their raw MathML
for mjx in body.xpath(".//mjx-container"):
    math_el = mjx.xpath(".//mjx-assistive-mml/math")
    if math_el:
        m = math_el[0]
        if mjx.get("display") == "true":
            m.set("display", "block")
        m.tail = mjx.tail
        mjx.getparent().replace(mjx, m)

# Unwrap in-text citation javascript links (keep text, drop dead href)
for a in body.xpath(".//a[@href='javascript:;']"):
    a.drop_tag()

# Copy figure images from the _files folder into figures/ and rewrite src
for img in body.xpath(".//img"):
    raw_src = unquote(img.get("src", ""))
    src_file = (html_in.parent / raw_src).resolve()
    if src_file.exists():
        dest = fig_dir / src_file.name
        shutil.copy2(src_file, dest)
        img.set("src", f"figures/{src_file.name}")

# Assemble minimal HTML document
parts = ["<!DOCTYPE html><html><head><meta charset='utf-8'></head><body>"]
if title:
    parts.append(f"<h1>{title[0].text_content().strip()}</h1>")
if authors:
    names = ", ".join(a.text_content().strip() for a in authors)
    parts.append(f"<p><strong>Authors:</strong> {names}</p>")
parts.append(lhtml.tostring(body, encoding="unicode"))
parts.append("</body></html>")

# Strip invisible Unicode word-joiners (\u2060) that OUP injects after inline math
html_clean.write_text("\n".join(parts).replace("\u2060", ""), encoding="utf-8")

# Convert to GitHub-Flavored Markdown with LaTeX math via Pandoc
subprocess.run([
    "pandoc", str(html_clean),
    "-f", "html-native_divs-native_spans",
    "-t", "gfm-raw_html+tex_math_dollars",
    "--wrap=none",
    "-o", str(md_out)
], check=True)
