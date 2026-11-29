"""Extract UpNote's own stylesheets into readable files, as a reference for
writing upnote-theme.css.

Usage: python dump_css.py [--browse] [UpNoteInstallDir]

Writes to the upnote-css folder next to this script:
  theme-variables.css   every theme color variable, with its light and dark
                        value and the CSS selectors that use it
  *.css                 UpNote's full stylesheets, formatted one rule per line

The output comes from your installed UpNote version, with any theme added by
apply_theme.py stripped out. It is UpNote's code, so it is git-ignored and
not part of this repository.
"""
import json
import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from apply_theme import END, START, find_install_dir  # noqa: E402

OUT_DIR = os.path.join(HERE, "upnote-css")
CSS_DIR = ["dist", "electron"]


def read_asar_css(asar_path: str) -> tuple:
    """Return ({filename: css text} for dist/electron/*.css, UpNote version)."""
    with open(asar_path, "rb") as f:
        asar = f.read()
    header_pickle_size = struct.unpack_from("<I", asar, 4)[0]
    header_len = struct.unpack_from("<I", asar, 12)[0]
    header = json.loads(asar[16:16 + header_len].decode("utf-8"))
    base = 8 + header_pickle_size

    def read(entry: dict) -> str:
        start = base + int(entry["offset"])
        return asar[start:start + entry["size"]].decode("utf-8")

    folder = header
    for part in CSS_DIR:
        folder = folder["files"][part]
    sheets = {name: read(entry) for name, entry in folder["files"].items()
              if name.endswith(".css") and "offset" in entry and not entry.get("unpacked")}
    try:
        version = json.loads(read(header["files"]["package.json"])).get("version", "?")
    except (KeyError, ValueError):
        version = "?"
    return sheets, version


def strip_injected_theme(css: str) -> str:
    si = css.find(START)
    if si < 0:
        return css
    ei = css.find(END, si)
    return css[:si] + (css[ei + len(END):] if ei >= 0 else "")


def split_top(text: str, sep: str) -> list:
    """Split on sep, ignoring separators inside quotes or parentheses."""
    parts, depth, quote, cur = [], 0, None, []
    for ch in text:
        if quote:
            if ch == quote:
                quote = None
        elif ch in "\"'":
            quote = ch
        elif ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        elif ch == sep and depth == 0:
            parts.append("".join(cur))
            cur = []
            continue
        cur.append(ch)
    parts.append("".join(cur))
    return parts


def format_css(css: str) -> str:
    """Pretty-print minified CSS: one declaration per line, nested blocks indented."""
    out, depth, quote, paren, buf = [], 0, None, 0, []
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)

    def flush_decls(text: str) -> None:
        for decl in split_top(text, ";"):
            decl = decl.strip()
            if decl:
                out.append("  " * depth + decl + ";")

    for ch in css:
        if quote:
            buf.append(ch)
            if ch == quote:
                quote = None
            continue
        if ch in "\"'":
            quote = ch
        elif ch == "(":
            paren += 1
        elif ch == ")":
            paren -= 1
        if paren == 0 and ch == "{":
            text = "".join(buf)
            # anything before the last ';' is a declaration (e.g. @import, @charset)
            *decls, selector = split_top(text, ";")
            flush_decls(";".join(decls))
            selector = ", ".join(s.strip() for s in split_top(selector, ","))
            out.append("  " * depth + selector.strip() + " {")
            depth += 1
            buf = []
        elif paren == 0 and ch == "}":
            flush_decls("".join(buf))
            depth = max(depth - 1, 0)
            out.append("  " * depth + "}")
            if depth == 0:
                out.append("")
            buf = []
        else:
            buf.append(ch)
    flush_decls("".join(buf))
    return "\n".join(out) + "\n"


def theme_block(css: str, selector: str) -> dict:
    """Return {variable: value} declared in the first `selector{...}` rule."""
    m = re.search(r"(?:^|[}\s,])" + re.escape(selector) + r"\{([^}]*)\}", css)
    if not m:
        return {}
    result = {}
    for decl in split_top(m.group(1), ";"):
        name, _, value = decl.partition(":")
        if name.strip().startswith("--"):
            result[name.strip()] = value.strip()
    return result


def variable_usage(all_css: str) -> dict:
    """Return {variable: [selectors that use var(variable)]}."""
    usage = {}
    flat = re.sub(r"/\*.*?\*/", "", all_css, flags=re.S)
    for m in re.finditer(r"([^{}]+)\{([^{}]*)\}", flat):
        parts = [" ".join(s.split()) for s in split_top(m.group(1), ",")]
        if not parts or parts[0].startswith("@"):
            continue
        for var in set(re.findall(r"var\((--[\w-]+)", m.group(2))):
            selectors = usage.setdefault(var, [])
            selectors.extend(p for p in parts if p and p not in selectors)
    return usage


def build_variables_reference(sheets: dict, version: str) -> str:
    combined = "\n".join(sheets.values())
    light = theme_block(combined, ".light-theme")
    dark = theme_block(combined, ".dark-theme")
    usage = variable_usage(combined)
    names = list(light) + [n for n in dark if n not in light]
    width = max(len(n) for n in names) + 1

    lines = [
        "/* ==========================================================================",
        f"   UpNote theme variables (UpNote {version})",
        "   Generated by dump_css.py from your installed UpNote. Reference only.",
        "",
        "   Copy any variable into the .light-theme.light-theme block of",
        "   upnote-theme.css (add !important) to change it.",
        "   Each line: light value; then the dark value and the selectors using it.",
        "   ========================================================================== */",
        "",
        ".light-theme {",
    ]
    for name in names:
        value = light.get(name, "(dark theme only)")
        used = usage.get(name, [])
        shown = ", ".join(used[:3]) + (f", +{len(used) - 3} more" if len(used) > 3 else "")
        lines.append(f"  {(name + ':').ljust(width)} {value};")
        lines.append(f"  /* dark: {dark.get(name, '-')} | used by: {shown or '-'} */")
    lines.append("}")
    return "\n".join(lines) + "\n"


def main() -> None:
    args = sys.argv[1:]
    positional = [a for a in args if not a.startswith("--")]
    install_dir = find_install_dir(positional[0] if positional else "", "--browse" in args)
    asar_path = os.path.join(install_dir, "resources", "app.asar")

    raw_sheets, version = read_asar_css(asar_path)
    sheets = {name: strip_injected_theme(css) for name, css in raw_sheets.items()}

    os.makedirs(OUT_DIR, exist_ok=True)
    for name, css in sheets.items():
        with open(os.path.join(OUT_DIR, name), "w", encoding="utf-8", newline="\n") as f:
            f.write(f"/* UpNote stylesheet dist/electron/{name} - reference only, generated by dump_css.py */\n\n")
            f.write(format_css(css))
    with open(os.path.join(OUT_DIR, "theme-variables.css"), "w", encoding="utf-8", newline="\n") as f:
        f.write(build_variables_reference(sheets, version))

    print(f"Wrote {len(sheets) + 1} files to {OUT_DIR}")
    print("Start with theme-variables.css - it lists every color you can change.")


if __name__ == "__main__":
    main()
