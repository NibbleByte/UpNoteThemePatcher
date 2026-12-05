#!/bin/zsh
# =============================================================================
#  Dump UpNote CSS (macOS)
#
#  Double-click this file in Finder. It extracts UpNote's own stylesheets into
#  readable files, as a reference for writing themes, and opens the folder
#  with them:
#
#    upnote-css/theme-variables.css   every theme color variable, with its light
#                                     and dark value and the CSS selectors
#                                     that use it - start here
#    upnote-css/*.css                 UpNote's full stylesheets, formatted one
#                                     rule per line
#
#  The output comes from your installed UpNote, with any theme added by the
#  patcher stripped out. It is UpNote's code, so it is git-ignored and not
#  part of this repository.
#
#  Needs nothing besides macOS (zsh and JavaScript for Automation). Same
#  output as dump_css.ps1 on Windows.
#
#  Options (from Terminal):
#    --browse   pick the UpNote.app location again
#    PATH.app   use this UpNote.app and skip the lookup
# =============================================================================

emulate -R zsh
setopt pipe_fail no_unset extended_glob

HERE=${0:A:h}
SETTINGS_FILE="$HERE/upnote-settings.txt"     # line 2: UpNote location (see "Apply UpNote Theme.command")
OUT_DIR="$HERE/upnote-css"

pause_if_double_clicked() {
  [[ -t 0 && -t 1 ]] && { print; read -sk1 "?Press any key to close..."; print }
}

die() {
  print -u2 "ERROR: $*"
  pause_if_double_clicked
  exit 1
}

browse=0 app_arg=""
while (( $# )); do
  case $1 in
    --browse)  browse=1; shift ;;
    -h|--help) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)        die "Unknown option: $1" ;;
    *)         app_arg=${1%/}; shift ;;
  esac
done

# Same lookup as "Apply UpNote Theme.command": argument, saved location,
# /Applications and ~/Applications, then a file browser.
is_app() {
  [[ -n $1 && -f $1/Contents/MacOS/UpNote && -f $1/Contents/Resources/app.asar ]]
}

find_app() {
  if [[ -n $app_arg ]]; then
    is_app "$app_arg" || die "No UpNote found at: $app_arg"
    print -r -- ${app_arg:A}; return
  fi
  local saved=""
  if (( ! browse )); then
    if [[ -f $SETTINGS_FILE ]]; then
      local -a lines=( "${(@f)$(<"$SETTINGS_FILE")}" )
      saved=${lines[2]:-}
    fi
    saved=${${saved##[[:space:]]#}%%[[:space:]]#}
  fi
  if [[ -n $saved ]]; then
    if is_app "$saved"; then print -r -- "$saved"; return; fi
    print -u2 "Saved UpNote location no longer valid: $saved"
  fi
  if (( ! browse )); then
    local p
    for p in /Applications/UpNote.app "$HOME/Applications/UpNote.app"; do
      if is_app "$p"; then print -r -- "$p"; return; fi
    done
  fi
  while true; do
    local picked
    picked=$(osascript -e 'POSIX path of (choose file with prompt "Locate UpNote.app" of type {"com.apple.application-bundle"} default location (path to applications folder))' 2>/dev/null) \
      || die "No UpNote.app selected - nothing done."
    picked=${picked%/}
    if is_app "$picked"; then
      local theme=""
      [[ -f $SETTINGS_FILE ]] && theme=${"$(<"$SETTINGS_FILE")"%%$'\n'*}   # keep line 1, the current theme
      print -r -- "$theme"$'\n'"$picked" > "$SETTINGS_FILE"
      print -u2 "Using UpNote at: $picked (remembered in ${SETTINGS_FILE:t})"
      print -r -- "$picked"; return
    fi
    print -u2 "That doesn't look like UpNote.app (needs Contents/Resources/app.asar): $picked"
  done
}

APP=$(find_app) || { pause_if_double_clicked; exit 1 }

# ---------------------------------------------------------------------------
# Extract and format (JavaScript for Automation)
# Usage: dump APP.asar OUT_DIR   Prints the number of files written.
# ---------------------------------------------------------------------------

dump() {
  osascript -l JavaScript - "$@" <<'JXA'
ObjC.import('Foundation');

const START = '\n/*UPNOTE-THEME-START*/\n';
const END = '\n/*UPNOTE-THEME-END*/\n';
const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

function b64ToBytes(s) {
  const out = []; let buf = 0, bits = 0;
  for (const ch of s) {
    if (ch === '=') break;
    buf = (buf << 6) | B64.indexOf(ch); bits += 6;
    if (bits >= 8) { bits -= 8; out.push((buf >> bits) & 255); }
  }
  return out;
}
const sub = (data, loc, n) => data.subdataWithRange($.NSMakeRange(loc, n));
const text = (data) => ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding));
function u32At(data, pos) {
  const b = b64ToBytes(ObjC.unwrap(sub(data, pos, 4).base64EncodedStringWithOptions(0)));
  return (b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24)) >>> 0;
}
function writeText(path, str) {
  const ok = $(str).writeToFileAtomicallyEncodingError($(path), true, $.NSUTF8StringEncoding, null);
  if (!ok) throw new Error('Cannot write ' + path);
}

function stripInjectedTheme(css) {
  const si = css.indexOf(START);
  if (si < 0) return css;
  const ei = css.indexOf(END, si);
  return css.slice(0, si) + (ei >= 0 ? css.slice(ei + END.length) : '');
}

// Split on sep, ignoring separators inside quotes or parentheses.
function splitTop(str, sep) {
  const parts = []; let depth = 0, quote = null, cur = '';
  for (const ch of str) {
    if (quote) { if (ch === quote) quote = null; }
    else if (ch === '"' || ch === "'") quote = ch;
    else if (ch === '(') depth++;
    else if (ch === ')') depth--;
    else if (ch === sep && depth === 0) { parts.push(cur); cur = ''; continue; }
    cur += ch;
  }
  parts.push(cur);
  return parts;
}

// Pretty-print minified CSS: one declaration per line, nested blocks indented.
function formatCss(css) {
  const out = []; let depth = 0, quote = null, paren = 0, buf = '';
  css = css.replace(/\/\*[\s\S]*?\*\//g, '');
  const flushDecls = (str) => {
    for (let decl of splitTop(str, ';')) {
      decl = decl.trim();
      if (decl) out.push('  '.repeat(depth) + decl + ';');
    }
  };
  for (const ch of css) {
    if (quote) {
      buf += ch;
      if (ch === quote) quote = null;
      continue;
    }
    if (ch === '"' || ch === "'") quote = ch;
    else if (ch === '(') paren++;
    else if (ch === ')') paren--;
    if (paren === 0 && ch === '{') {
      // anything before the last ';' is a declaration (e.g. @import, @charset)
      const pieces = splitTop(buf, ';');
      const selector = pieces.pop();
      flushDecls(pieces.join(';'));
      const sel = splitTop(selector, ',').map((s) => s.trim()).join(', ');
      out.push('  '.repeat(depth) + sel.trim() + ' {');
      depth++;
      buf = '';
    } else if (paren === 0 && ch === '}') {
      flushDecls(buf);
      depth = Math.max(depth - 1, 0);
      out.push('  '.repeat(depth) + '}');
      if (depth === 0) out.push('');
      buf = '';
    } else {
      buf += ch;
    }
  }
  flushDecls(buf);
  return out.join('\n') + '\n';
}

// {variable: value} declared in the first `selector{...}` rule.
function themeBlock(css, selector) {
  const esc = selector.replace(/[.*+?^${}()|[\]\\\-]/g, '\\$&');
  const m = new RegExp('(?:^|[}\\s,])' + esc + '\\{([^}]*)\\}').exec(css);
  const result = {};
  if (!m) return result;
  for (const decl of splitTop(m[1], ';')) {
    const i = decl.indexOf(':');
    const name = (i < 0 ? decl : decl.slice(0, i)).trim();
    if (name.startsWith('--')) result[name] = (i < 0 ? '' : decl.slice(i + 1)).trim();
  }
  return result;
}

// {variable: [selectors that use var(variable)]}
function variableUsage(allCss) {
  const usage = {};
  const flat = allCss.replace(/\/\*[\s\S]*?\*\//g, '');
  for (const m of flat.matchAll(/([^{}]+)\{([^{}]*)\}/g)) {
    const parts = splitTop(m[1], ',').map((s) => s.trim().split(/\s+/).join(' '));
    if (!parts.length || parts[0].startsWith('@')) continue;
    const vars = new Set([...m[2].matchAll(/var\((--[\w-]+)/g)].map((v) => v[1]));
    for (const v of vars) {
      const selectors = usage[v] || (usage[v] = []);
      for (const p of parts) if (p && !selectors.includes(p)) selectors.push(p);
    }
  }
  return usage;
}

function variablesReference(sheets, version) {
  const combined = Object.values(sheets).join('\n');
  const light = themeBlock(combined, '.light-theme');
  const dark = themeBlock(combined, '.dark-theme');
  const usage = variableUsage(combined);
  const names = Object.keys(light).concat(Object.keys(dark).filter((n) => !(n in light)));
  const width = Math.max(...names.map((n) => n.length)) + 1;
  const lines = [
    '/* ==========================================================================',
    `   UpNote theme variables (UpNote ${version})`,
    '   Generated by "Dump UpNote CSS" from your installed UpNote. Reference only.',
    '',
    '   Copy any variable into the .light-theme.light-theme block of your',
    '   theme CSS (.dark-theme.dark-theme for a dark theme) and add',
    '   !important to change it.',
    '   Each line: light value; then the dark value and the selectors using it.',
    '   ========================================================================== */',
    '',
    '.light-theme {',
  ];
  for (const name of names) {
    const value = name in light ? light[name] : '(dark theme only)';
    const used = usage[name] || [];
    const shown = used.slice(0, 3).join(', ') + (used.length > 3 ? `, +${used.length - 3} more` : '');
    lines.push(`  ${(name + ':').padEnd(width)} ${value};`);
    lines.push(`  /* dark: ${name in dark ? dark[name] : '-'} | used by: ${shown || '-'} */`);
  }
  lines.push('}');
  return lines.join('\n') + '\n';
}

function run(argv) {
  const [asarPath, outDir] = argv;
  // asar: [uint32 4][uint32 pickleSize][uint32 payload][uint32 strLen][header JSON]... data
  const asar = $.NSData.dataWithContentsOfFile($(asarPath));
  if (asar.isNil()) throw new Error('Cannot read ' + asarPath);
  const base = 8 + u32At(asar, 4);
  const header = JSON.parse(text(sub(asar, 16, u32At(asar, 12))));
  const read = (e) => text(sub(asar, base + Number(e.offset), Number(e.size)));

  let folder = header;
  for (const part of ['dist', 'electron']) folder = folder.files[part];
  const sheets = {};
  for (const [name, e] of Object.entries(folder.files))
    if (name.endsWith('.css') && e.offset !== undefined && !e.unpacked) sheets[name] = stripInjectedTheme(read(e));
  let version = '?';
  try { version = JSON.parse(read(header.files['package.json'])).version || '?'; } catch (e) {}

  $.NSFileManager.defaultManager.createDirectoryAtPathWithIntermediateDirectoriesAttributesError($(outDir), true, $(), null);
  for (const [name, css] of Object.entries(sheets))
    writeText(outDir + '/' + name,
      `/* UpNote stylesheet dist/electron/${name} - reference only, generated by "Dump UpNote CSS" */\n\n` + formatCss(css));
  writeText(outDir + '/theme-variables.css', variablesReference(sheets, version));
  return String(Object.keys(sheets).length + 1);
}
JXA
}

print "Reading UpNote's stylesheets from: $APP"
count=$(dump "$APP/Contents/Resources/app.asar" "$OUT_DIR" 2>&1) || die "Extracting the stylesheets failed: $count"
print "Wrote $count files to $OUT_DIR"
print "Start with theme-variables.css - it lists every color you can change."
open "$OUT_DIR"
exit 0
