#!/bin/zsh
# =============================================================================
#  Apply UpNote Theme (macOS)
#
#  Double-click this file in Finder. It opens a window for picking one of the
#  themes in the themes folder (theme_picker.js) and puts it into UpNote,
#  closing and restarting UpNote as needed. Use "Reapply" in that window after
#  editing the theme or after UpNote updates itself.
#
#  Needs nothing besides macOS: it uses zsh, JavaScript for Automation
#  (osascript) and Apple's own command-line tools.
#
#  Options (from Terminal, or in a copy of this file - see the README):
#    --css PATH     apply this theme file right away, without the window
#    --remove       restore UpNote's original look
#    --browse       pick the UpNote.app location again
#    --no-restart   don't close/start UpNote (it must not be running)
#    PATH.app       use this UpNote.app and skip the lookup
#
#  upnote-settings.txt (next to this file) has two lines: the current theme
#  (its path inside the themes folder, or its full path if it is elsewhere)
#  and the location of UpNote.app.
#
#  How it works:
#    1. A copy of UpNote.app is made in the staging folder below, the theme is
#       appended to dist/electron/renderer.css inside its app.asar, and the
#       asar integrity hash in its Info.plist is updated.
#    2. The copy is signed again with a local certificate that this script
#       creates once and keeps in its own keychain file (not your login
#       keychain). Entitlements that only Apple can grant to UpNote (Sign in
#       with Apple, keychain sharing, associated domains) are left out.
#    3. The copy replaces /Applications/UpNote.app. The App Store original is
#       kept as UpNote.app.original for --remove. Replacing the App Store copy
#       needs your password, because it belongs to the system.
# =============================================================================

emulate -R zsh
setopt pipe_fail no_unset extended_glob

HERE=${0:A:h}
SETTINGS_FILE="$HERE/upnote-settings.txt"
THEMES_DIR="$HERE/themes"
PICKER="$HERE/theme_picker.js"
SUPPORT_DIR="$HOME/Library/Application Support/UpNoteThemePatcher"
STAGING_DIR="$SUPPORT_DIR/staging"
BACKUP_PATH="$SUPPORT_DIR/UpNote.app.original"   # not *.app, so not listed as a 2nd UpNote
KEYCHAIN="$SUPPORT_DIR/signing.keychain-db"
KEYCHAIN_PASSWORD_FILE="$SUPPORT_DIR/signing-keychain-password"
CERT_NAME="UpNote Theme Patcher (local)"
PATCHED_KEY="UpNoteThemePatcher"                 # marker in the patched Info.plist
PLISTBUDDY=/usr/libexec/PlistBuddy
RESTRICTED_ENTITLEMENTS=(
  com.apple.application-identifier
  com.apple.developer.team-identifier
  com.apple.developer.applesignin
  com.apple.developer.associated-domains
  keychain-access-groups
)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

pause_if_double_clicked() {
  # Keep the Terminal window readable when something went wrong.
  [[ -t 0 && -t 1 ]] && { print; read -sk1 "?Press any key to close..."; print }
}

die() {
  print -u2 "ERROR: $*"
  pause_if_double_clicked
  exit 1
}

# Run a command; on failure, stop with its error output.
run() {
  local what=$1; shift
  local out
  out=$("$@" 2>&1) || die "$what failed: $out"
}

# AppleScript string literal
as_string() {
  local s=${1//\\/\\\\}
  print -r -- "\"${s//\"/\\\"}\""
}

# ---------------------------------------------------------------------------
# Options
# ---------------------------------------------------------------------------

css_arg="" remove=0 browse=0 restart=1 app_arg=""
while (( $# )); do
  case $1 in
    --css)        (( $# >= 2 )) || die "--css needs a file path"; css_arg=$2; shift 2 ;;
    --css=*)      css_arg=${1#--css=}; shift ;;
    --remove)     remove=1; shift ;;
    --browse)     browse=1; shift ;;
    --no-restart) restart=0; shift ;;
    -h|--help)    sed -n '3,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)           die "Unknown option: $1" ;;
    *)            app_arg=${1%/}; shift ;;
  esac
done

# ---------------------------------------------------------------------------
# Settings (upnote-settings.txt) and theme names
# ---------------------------------------------------------------------------

trim() { local s=${1##[[:space:]]#}; print -r -- "${s%%[[:space:]]#}" }

# Sets SETTING_THEME and SETTING_APP (either may be empty).
read_settings() {
  SETTING_THEME="" SETTING_APP=""
  if [[ -f $SETTINGS_FILE ]]; then
    local -a lines=( "${(@f)$(<"$SETTINGS_FILE")}" )
    SETTING_THEME=$(trim "${lines[1]:-}")
    SETTING_APP=$(trim "${lines[2]:-}")
  fi
}

# save_settings THEME APP
save_settings() {
  print -r -- "$1"$'\n'"$2" > "$SETTINGS_FILE" || die "Cannot write $SETTINGS_FILE"
}

# How a theme is shown and saved: its path inside the themes folder
# (e.g. Dark/nord.css), or its full path if it is somewhere else.
theme_name() {
  local root=${THEMES_DIR:A}/
  if [[ $1 == $root* ]]; then print -r -- "${1#$root}"; else print -r -- "$1"; fi
}

# ---------------------------------------------------------------------------
# Finding UpNote and the theme
# ---------------------------------------------------------------------------

is_app() {
  [[ -n $1 && -f $1/Contents/MacOS/UpNote && -f $1/Contents/Resources/app.asar ]]
}

is_patched() {
  [[ $($PLISTBUDDY -c "Print :$PATCHED_KEY" "$1/Contents/Info.plist" 2>/dev/null) == true ]]
}

find_app() {
  if [[ -n $app_arg ]]; then
    is_app "$app_arg" || die "No UpNote found at: $app_arg"
    print -r -- ${app_arg:A}; return
  fi
  if (( ! browse )) && [[ -n $SETTING_APP ]]; then
    if is_app "$SETTING_APP"; then print -r -- "$SETTING_APP"; return; fi
    print -u2 "Saved UpNote location no longer valid: $SETTING_APP"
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
      || die "No UpNote.app selected - nothing changed."
    picked=${picked%/}
    if is_app "$picked"; then
      save_settings "$SETTING_THEME" "$picked"
      print -u2 "Using UpNote at: $picked (remembered in ${SETTINGS_FILE:t})"
      print -r -- "$picked"; return
    fi
    print -u2 "That doesn't look like UpNote.app (needs Contents/Resources/app.asar): $picked"
  done
}

resolve_css() {
  local c
  if [[ $css_arg == /* ]]; then c=($css_arg); else c=("$PWD/$css_arg" "$HERE/$css_arg"); fi
  local p
  for p in $c; do
    if [[ -f $p ]]; then print -r -- ${p:A}; return; fi
  done
  die "Theme CSS not found: $css_arg"
}

# ---------------------------------------------------------------------------
# Closing / starting UpNote (only the copy at $APP)
# ---------------------------------------------------------------------------

upnote_pids() {
  local want=${APP:A}/Contents/MacOS/UpNote pid comm
  ps -axo pid=,comm= | while read -r pid comm; do
    [[ -n $comm && ${comm:A} == $want ]] && print $pid
  done
}

close_upnote() {
  [[ -n $(upnote_pids) ]] || return 0
  print "Closing UpNote..."
  osascript -e "tell application $(as_string "$APP") to quit" >/dev/null 2>&1
  local sig i
  for sig in none TERM KILL; do
    [[ $sig != none ]] && upnote_pids | while read -r pid; do kill -$sig $pid 2>/dev/null; done
    for i in {1..20}; do
      [[ -z $(upnote_pids) ]] && return 0
      sleep 0.5
    done
  done
  die "Could not close UpNote - quit it manually and try again."
}

# ---------------------------------------------------------------------------
# app.asar: replace the theme block in renderer.css (JavaScript for Automation)
#
# Usage: patch_asar IN.asar OUT.asar [THEME.css]   (no CSS = remove the theme)
# Prints: <changed 0/1> <sha256 of old header> <sha256 of new header>
# Writes OUT.asar only when something changed.
# ---------------------------------------------------------------------------

patch_asar() {
  osascript -l JavaScript - "$@" <<'JXA'
ObjC.import('Foundation');
ObjC.bindFunction('CC_SHA256', ['void *', ['void *', 'unsigned int', 'void *']]);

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
function bytesToData(bytes) {          // byte array -> NSData
  let s = '';
  for (let i = 0; i < bytes.length; i += 3) {
    const n = (bytes[i] << 16) | ((bytes[i + 1] || 0) << 8) | (bytes[i + 2] || 0);
    s += B64[(n >> 18) & 63] + B64[(n >> 12) & 63] +
         (i + 1 < bytes.length ? B64[(n >> 6) & 63] : '=') + (i + 2 < bytes.length ? B64[n & 63] : '=');
  }
  return $.NSData.alloc.initWithBase64EncodedStringOptions($(s), 0);
}
const len = (data) => Number(data.length);   // NSData lengths arrive as strings in JXA
const range = (loc, n) => $.NSMakeRange(loc, n);
const sub = (data, loc, len) => data.subdataWithRange(range(loc, len));
const utf8 = (str) => $(str).dataUsingEncoding($.NSUTF8StringEncoding);
const text = (data) => ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding));
function u32At(data, pos) {
  const b = b64ToBytes(ObjC.unwrap(sub(data, pos, 4).base64EncodedStringWithOptions(0)));
  return (b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24)) >>> 0;
}
const u32 = (n) => [n & 255, (n >>> 8) & 255, (n >>> 16) & 255, (n >>> 24) & 255];
function sha256(data) {
  const out = $.NSMutableData.dataWithLength(32);
  $.CC_SHA256(data.bytes, len(data), out.mutableBytes);
  return b64ToBytes(ObjC.unwrap(out.base64EncodedStringWithOptions(0)))
    .map((x) => x.toString(16).padStart(2, '0')).join('');
}

function run(argv) {
  const [inPath, outPath, cssPath] = argv;
  // asar: [uint32 4][uint32 pickleSize][uint32 payload][uint32 strLen][header JSON]... data
  const asar = $.NSData.dataWithContentsOfFile($(inPath));
  if (asar.isNil()) throw new Error('Cannot read ' + inPath);
  const pickleSize = u32At(asar, 4), headerLen = u32At(asar, 12);
  const base = 8 + pickleSize;
  const oldHeader = sub(asar, 16, headerLen);
  const header = JSON.parse(text(oldHeader));

  let node = header;
  for (const part of ['dist', 'electron', 'renderer.css']) {
    node = node.files && node.files[part];
    if (!node) throw new Error('renderer.css not found in app.asar');
  }
  const offset = Number(node.offset), oldSize = Number(node.size);
  const oldCss = sub(asar, base + offset, oldSize);
  let css = text(oldCss);
  const si = css.indexOf(START);
  if (si >= 0) {
    const ei = css.indexOf(END, si);
    css = css.slice(0, si) + (ei >= 0 ? css.slice(ei + END.length) : '');
  }
  if (cssPath) {
    const theme = $.NSString.stringWithContentsOfFileEncodingError($(cssPath), $.NSUTF8StringEncoding, null);
    if (theme.isNil()) throw new Error('Cannot read ' + cssPath + ' as UTF-8 text');
    css += START + ObjC.unwrap(theme).replace(/^\uFEFF/, '') + END;
  }
  const newCss = utf8(css);
  const oldHash = sha256(oldHeader);
  if (newCss.isEqualToData(oldCss)) return ['0', oldHash, oldHash].join(' ');

  // Only renderer.css changes size: files stored after it move by the difference.
  const newSize = len(newCss);
  const delta = newSize - oldSize;
  (function shift(n) {
    for (const child of Object.values(n.files || {})) {
      if (child.files) { shift(child); continue; }
      if (child === node || child.unpacked || child.link || child.offset === undefined) continue;
      if (Number(child.offset) > offset) child.offset = String(Number(child.offset) + delta);
    }
  })(header);
  const blockSize = (node.integrity && node.integrity.blockSize) || 4 * 1024 * 1024;
  const blocks = [];
  for (let i = 0; i < newSize; i += blockSize)
    blocks.push(sha256(sub(newCss, i, Math.min(blockSize, newSize - i))));
  if (!blocks.length) blocks.push(sha256($.NSData.data));
  node.integrity = { algorithm: 'SHA256', hash: sha256(newCss), blockSize: blockSize, blocks: blocks };
  node.size = newSize;

  const newHeader = utf8(JSON.stringify(header));
  const newHeaderLen = len(newHeader);
  const padded = Math.ceil((4 + newHeaderLen) / 4) * 4;
  const headerPickleLen = 4 + padded;
  const out = $.NSMutableData.data;
  out.appendData(bytesToData([...u32(4), ...u32(headerPickleLen), ...u32(padded), ...u32(newHeaderLen)]));
  out.appendData(newHeader);
  out.appendData(bytesToData(new Array(headerPickleLen - 8 - newHeaderLen).fill(0)));
  out.appendData(sub(asar, base, offset));
  out.appendData(newCss);
  out.appendData(sub(asar, base + offset + oldSize, len(asar) - (base + offset + oldSize)));
  if (!out.writeToFileAtomically($(outPath), true)) throw new Error('Cannot write ' + outPath);
  return ['1', oldHash, sha256(newHeader)].join(' ');
}
JXA
}

# ---------------------------------------------------------------------------
# Local signing certificate (created once, kept in its own keychain)
# ---------------------------------------------------------------------------

find_identity() {
  security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null \
    | awk -v name="\"$CERT_NAME\"" 'index($0, name) && $1 ~ /\)$/ { print $2; exit }'
}

signing_identity() {
  mkdir -p "$SUPPORT_DIR"
  if [[ -f $KEYCHAIN && -f $KEYCHAIN_PASSWORD_FILE ]]; then
    run "Unlocking the signing keychain" security unlock-keychain -p "$(<"$KEYCHAIN_PASSWORD_FILE")" "$KEYCHAIN"
    local id=$(find_identity)
    if [[ -n $id ]]; then print -r -- $id; return; fi
  fi
  rm -f "$KEYCHAIN" "$KEYCHAIN_PASSWORD_FILE"

  print -u2 "Creating a local code-signing certificate (one time)..."
  local password=$(/usr/bin/openssl rand -hex 16)
  (umask 077; print -r -- "$password" > "$KEYCHAIN_PASSWORD_FILE")
  local tmp=$(mktemp -d)
  print -r -- "[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $CERT_NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning" > "$tmp/cert.cnf"
  # Apple's own openssl (LibreSSL): its PKCS#12 files can be imported by `security`.
  run "Creating the certificate" /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -days 7300 -config "$tmp/cert.cnf"
  run "Packaging the certificate" /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" \
    -in "$tmp/cert.pem" -out "$tmp/id.p12" -passout "pass:$password"
  run "Creating the signing keychain" security create-keychain -p "$password" "$KEYCHAIN"
  run "Configuring the signing keychain" security set-keychain-settings "$KEYCHAIN"   # no auto-lock
  run "Unlocking the signing keychain" security unlock-keychain -p "$password" "$KEYCHAIN"
  run "Importing the certificate" security import "$tmp/id.p12" -k "$KEYCHAIN" -P "$password" -T /usr/bin/codesign
  run "Allowing codesign to use the certificate" \
    security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$KEYCHAIN"
  rm -rf "$tmp"
  local id=$(find_identity)
  [[ -n $id ]] || die "The new signing certificate wasn't found in its keychain."
  print -r -- $id
}

# Sign every nested helper, then the app, keeping each one's entitlements
# except the ones that need Apple's provisioning.
sign_app() {
  local app=$1 identity=$2 tmp=$(mktemp -d)
  local -a parts original_list
  parts=( "$app"/Contents/Frameworks/*.(framework|app|dylib)(N) "$app"/Contents/Library/LoginItems/*.app(N) "$app" )

  # codesign only finds identities in keychains on the user's search list, so
  # the signing keychain is added for the signing and the list restored after.
  original_list=( ${(f)"$(security list-keychains -d user)"} )
  original_list=( ${${original_list## #\"}%\"} )
  original_list=( ${original_list:#$KEYCHAIN} )   # left over from an interrupted run
  setopt local_traps
  trap 'security list-keychains -d user -s $original_list; exit 1' INT TERM HUP
  security list-keychains -d user -s $original_list "$KEYCHAIN"
  local part i=0 ents key failed=""
  for part in $parts; do
    (( i++ ))
    ents="$tmp/$i.plist"
    codesign -d --entitlements - --xml "$part" > "$ents" 2>/dev/null
    local -a args=( --force --sign "$identity" --keychain "$KEYCHAIN" )
    if [[ -s $ents ]]; then
      for key in $RESTRICTED_ENTITLEMENTS; do
        $PLISTBUDDY -c "Delete :$key" "$ents" >/dev/null 2>&1
      done
      args+=( --entitlements "$ents" )
    fi
    failed=$(codesign $args "$part" 2>&1) && failed="" || { failed="Signing ${part:t} failed: $failed"; break; }
  done
  security list-keychains -d user -s $original_list   # restore before anything can stop the script
  rm -rf "$tmp"
  [[ -z $failed ]] || die "$failed"
  run "Checking the new signature" codesign --verify --deep --strict "$app"
}

# ---------------------------------------------------------------------------
# Swapping UpNote.app
# ---------------------------------------------------------------------------

as_admin() {   # as_admin SCRIPT PROMPT - run as root via the macOS password dialog
  local err
  err=$(osascript -e "do shell script $(as_string "$1") with administrator privileges with prompt $(as_string "$2")" 2>&1 >/dev/null) || {
    [[ $err == *-128* ]] && die "Cancelled - nothing changed."
    die "Replacing UpNote.app failed: $err"
  }
}

writable() { [[ -w ${1:h} ]] && [[ ! -e $1 || -w $1 ]] }

# install STAGED KEEP_ORIGINAL - put the staged app at $APP. With
# KEEP_ORIGINAL=1 the current app becomes the backup for --remove.
install_app() {
  local staged=$1 keep=$2 old="$SUPPORT_DIR/previous.app.tmp" script
  if (( keep )); then
    script="rm -rf ${(q)BACKUP_PATH} && mv ${(q)APP} ${(q)BACKUP_PATH} && mv ${(q)staged} ${(q)APP}"
  else
    script="rm -rf ${(q)old} && mv ${(q)APP} ${(q)old} && mv ${(q)staged} ${(q)APP} && rm -rf ${(q)old}"
  fi
  if writable "$APP" && { (( ! keep )) || writable "$BACKUP_PATH" }; then
    local err
    err=$(/bin/sh -c "$script" 2>&1) || die "Replacing UpNote.app failed: $err"
    return
  fi
  print "macOS will ask for your password to replace UpNote in Applications (the App Store copy belongs to the system)."
  as_admin "$script" "UpNote Theme Patcher wants to replace UpNote.app with the themed version."
}

# ---------------------------------------------------------------------------
# Apply / remove
# ---------------------------------------------------------------------------

apply_theme() {
  local css=$1
  print "Theme: $css"
  mkdir -p "$SUPPORT_DIR"
  local new_asar="$SUPPORT_DIR/app.asar.new" result
  result=$(patch_asar "$APP/Contents/Resources/app.asar" "$new_asar" "$css" 2>&1) \
    || die "Patching app.asar failed: $result"
  local -a r=( ${=result} )
  local changed=$r[1] old_hash=$r[2] new_hash=$r[3]
  if [[ $changed != 1 ]]; then
    print "Theme already up to date - nothing to do."
    if (( restart )) && [[ -z $(upnote_pids) ]]; then open "$APP"; fi
    return 0
  fi
  local plist_hash
  plist_hash=$($PLISTBUDDY -c "Print :ElectronAsarIntegrity:Resources/app.asar:hash" "$APP/Contents/Info.plist" 2>/dev/null)
  if [[ $plist_hash != $old_hash ]]; then
    rm -f "$new_asar"
    die "asar integrity hash not found in Info.plist - unknown UpNote build, nothing changed."
  fi
  (( restart )) || [[ -z $(upnote_pids) ]] || die "UpNote is running - close it first (or run without --no-restart)."

  local was_patched=0
  is_patched "$APP" && was_patched=1
  local identity
  identity=$(signing_identity) || { pause_if_double_clicked; exit 1 }

  print "Building the themed UpNote..."
  rm -rf "$STAGING_DIR"; mkdir -p "$STAGING_DIR"
  local staged="$STAGING_DIR/UpNote.app"
  run "Copying UpNote.app" ditto "$APP" "$staged"
  mv -f "$new_asar" "$staged/Contents/Resources/app.asar"
  local info="$staged/Contents/Info.plist"
  run "Updating Info.plist" $PLISTBUDDY -c "Set :ElectronAsarIntegrity:Resources/app.asar:hash $new_hash" "$info"
  $PLISTBUDDY -c "Delete :$PATCHED_KEY" "$info" >/dev/null 2>&1
  run "Marking Info.plist" $PLISTBUDDY -c "Add :$PATCHED_KEY bool true" "$info"
  sign_app "$staged" "$identity"

  (( restart )) && close_upnote
  install_app "$staged" $(( ! was_patched ))
  rm -rf "$STAGING_DIR"
  if (( ! was_patched )); then print "The original UpNote is kept in $BACKUP_PATH for --remove."; fi
  print "Custom theme applied."
  if (( restart )); then
    (( was_patched )) || print 'If macOS asks whether to open the changed UpNote, click "Open Anyway" (usually only the first time).'
    open "$APP"
  fi
}

remove_theme() {
  if ! is_patched "$APP"; then
    print "UpNote isn't patched - nothing to remove."
    return
  fi
  if ! is_app "$BACKUP_PATH" || is_patched "$BACKUP_PATH"; then
    die "The original UpNote isn't in $BACKUP_PATH. To undo the theme, delete UpNote from Applications and install it again from the App Store."
  fi
  if (( restart )); then
    close_upnote
  elif [[ -n $(upnote_pids) ]]; then
    die "UpNote is running - close it first (or run without --no-restart)."
  fi
  print "macOS will ask for your password to put the original UpNote back."
  as_admin "rm -rf ${(q)APP} && mv ${(q)BACKUP_PATH} ${(q)APP}" \
    "UpNote Theme Patcher wants to restore the original UpNote.app."
  print "Custom theme removed - the original UpNote is back."
  if (( restart )); then open "$APP"; fi
}

# ---------------------------------------------------------------------------

# die() inside $(...) can't pause the window, so pause here instead.
read_settings
CSS=""
[[ -z $css_arg ]] || (( remove )) || CSS=$(resolve_css) || { pause_if_double_clicked; exit 1 }
APP=$(find_app) || { pause_if_double_clicked; exit 1 }
SAVE_APP=$APP
[[ -z $app_arg ]] || SAVE_APP=$SETTING_APP   # a PATH.app argument is used, not remembered

if (( remove )); then
  remove_theme
  save_settings "" "$SAVE_APP"
elif [[ -n $CSS ]]; then
  apply_theme "$CSS"
  save_settings "$(theme_name "$CSS")" "$SAVE_APP"
else
  # No theme given: open the window for picking one. It applies themes by
  # running this file again with --css or --remove, so all the changes to
  # UpNote are made by the code above.
  [[ -f $PICKER ]] || die "${PICKER:t} not found next to this script - use --css to apply a theme."
  save_settings "$SETTING_THEME" "$SAVE_APP"   # remember where UpNote is
  print "Pick a theme in the UpNote Theme Patcher window."
  osascript -l JavaScript "$PICKER" "${0:A}" "$THEMES_DIR" "$SETTINGS_FILE" "$APP" $restart \
    || die "The theme picker window failed to open."
fi
exit 0   # every failure above stops through die()
