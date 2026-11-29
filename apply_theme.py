"""Inject a theme CSS into UpNote's app.asar (appended to renderer.css)
and update the asar integrity hash embedded in UpNote.exe.
Safe to re-run: the previously injected block is replaced, never duplicated.

Usage: python apply_theme.py [--css PATH] [--remove] [--browse] [--no-restart] [UpNoteInstallDir]

  --css PATH    theme CSS to apply (default: upnote-theme.css next to this script);
                relative paths are tried against the current folder, then this script's folder
  --remove      restore UpNote's original look
  --browse      ask for the UpNote.exe location even if one is already known
  --no-restart  don't close/start UpNote (it must not be running)

Where UpNote is looked for, in order:
  1. the UpNoteInstallDir argument
  2. this script's own folder (if UpNote.exe is right next to it)
  3. the location chosen last time (saved in upnote-path.txt)
  4. otherwise a file browser opens so you can pick UpNote.exe

Requires only the Python 3 standard library.
"""
import argparse
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
SAVED_PATH_FILE = os.path.join(HERE, "upnote-path.txt")
DEFAULT_CSS = "upnote-theme.css"
EXE_NAME = "UpNote.exe"
TARGET = ["dist", "electron", "renderer.css"]
START = "\n/*UPNOTE-THEME-START*/\n"
END = "\n/*UPNOTE-THEME-END*/\n"


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def die(msg: str) -> None:
    print("ERROR: " + msg, file=sys.stderr)
    sys.exit(1)


# ---------------------------------------------------------------------------
# Finding the UpNote install
# ---------------------------------------------------------------------------

def is_install_dir(path: str) -> bool:
    return bool(path) and os.path.isfile(os.path.join(path, EXE_NAME)) \
        and os.path.isfile(os.path.join(path, "resources", "app.asar"))


def browse_for_exe() -> str:
    """Show a Windows 'Open' dialog for UpNote.exe; return its folder or ''."""
    start_dir = next((d for d in (os.path.expandvars(r"%LOCALAPPDATA%\Programs"),
                                  os.environ.get("ProgramFiles", ""))
                      if d and os.path.isdir(d)), HERE)
    try:
        import tkinter
        from tkinter import filedialog
    except ImportError:
        print("Enter the full path of UpNote.exe (tkinter is not available for a file browser):")
        picked = input("> ").strip().strip('"')
    else:
        root = tkinter.Tk()
        root.withdraw()
        root.attributes("-topmost", True)  # keep the dialog above the console window
        picked = filedialog.askopenfilename(
            parent=root,
            title="Locate UpNote.exe",
            initialdir=start_dir,
            filetypes=[("UpNote", EXE_NAME), ("Programs", "*.exe")],
        )
        root.destroy()
    if not picked:
        return ""
    picked = os.path.abspath(picked)
    return os.path.dirname(picked) if os.path.isfile(picked) else picked


def find_install_dir(cli_dir: str, force_browse: bool) -> str:
    if cli_dir:
        if not is_install_dir(cli_dir):
            die(f"No UpNote install found in: {cli_dir}")
        return os.path.abspath(cli_dir)
    if is_install_dir(HERE):
        return HERE
    if not force_browse and os.path.isfile(SAVED_PATH_FILE):
        with open(SAVED_PATH_FILE, encoding="utf-8") as f:
            saved = f.read().strip()
        if is_install_dir(saved):
            return saved
        print(f"Saved UpNote location no longer valid: {saved}")
    while True:
        picked = browse_for_exe()
        if not picked:
            die("No UpNote.exe selected - nothing changed.")
        if is_install_dir(picked):
            with open(SAVED_PATH_FILE, "w", encoding="utf-8") as f:
                f.write(picked + "\n")
            print(f"Using UpNote at: {picked} (remembered in {os.path.basename(SAVED_PATH_FILE)})")
            return picked
        print(f"That folder doesn't look like an UpNote install "
              f"(needs {EXE_NAME} and resources\\app.asar): {picked}")


# ---------------------------------------------------------------------------
# Closing / starting UpNote (only the copy in install_dir)
# ---------------------------------------------------------------------------

def upnote_pids(exe_path: str) -> list:
    ps = ("Get-Process -Name UpNote -ErrorAction SilentlyContinue | "
          "ForEach-Object { \"$($_.Id)|$($_.Path)\" }")
    out = subprocess.run(["powershell", "-NoProfile", "-Command", ps],
                         capture_output=True, text=True).stdout
    want = os.path.normcase(os.path.abspath(exe_path))
    pids = []
    for line in out.splitlines():
        pid, _, path = line.partition("|")
        if path and os.path.normcase(os.path.abspath(path)) == want:
            pids.append(pid.strip())
    return pids


def close_upnote(exe_path: str) -> bool:
    """Close UpNote politely, then forcibly if needed. Returns True if it was running."""
    pids = upnote_pids(exe_path)
    if not pids:
        return False
    print("Closing UpNote...")
    pid_args = [a for p in pids for a in ("/pid", p)]
    subprocess.run(["taskkill", *pid_args], capture_output=True)
    for _ in range(10):
        time.sleep(0.5)
        if not upnote_pids(exe_path):
            return True
    subprocess.run(["taskkill", "/f", "/t", *[a for p in upnote_pids(exe_path) for a in ("/pid", p)]],
                   capture_output=True)
    time.sleep(1)
    if upnote_pids(exe_path):
        die("Could not close UpNote - close it manually and try again.")
    return True


# ---------------------------------------------------------------------------
# Patching
# ---------------------------------------------------------------------------

def resolve_css_path(css_arg: str) -> str:
    """Absolute path of the theme CSS. Relative paths are tried against the
    current folder first, then this script's folder."""
    if not css_arg:
        path = os.path.join(HERE, DEFAULT_CSS)
        if not os.path.isfile(path):
            die(f"{DEFAULT_CSS} not found next to the script - use --css to pick a theme file.")
        return path
    candidates = [css_arg] if os.path.isabs(css_arg) else [os.path.abspath(css_arg), os.path.join(HERE, css_arg)]
    for path in candidates:
        if os.path.isfile(path):
            return os.path.abspath(path)
    die(f"Theme CSS not found: {css_arg}")


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Apply a custom CSS theme to the UpNote desktop app.")
    p.add_argument("install_dir", nargs="?", default="", metavar="UpNoteInstallDir",
                   help="UpNote folder (skips the lookup, not saved)")
    p.add_argument("--css", default="", metavar="PATH",
                   help=f"theme CSS to apply, absolute or relative (default: {DEFAULT_CSS})")
    p.add_argument("--remove", action="store_true", help="restore UpNote's original look")
    p.add_argument("--browse", action="store_true", help="ask for the UpNote.exe location again")
    p.add_argument("--no-restart", action="store_true",
                   help="don't close/start UpNote (it must not be running)")
    return p.parse_args()


def main() -> None:
    args = parse_args()
    remove = args.remove
    restart = not args.no_restart
    css_path = None if remove else resolve_css_path(args.css)
    install_dir = find_install_dir(args.install_dir, args.browse)

    asar_path = os.path.join(install_dir, "resources", "app.asar")
    exe_path = os.path.join(install_dir, EXE_NAME)
    if css_path:
        print(f"Theme: {css_path}")

    # ---- read asar: [uint32 4][uint32 pickleSize][uint32 payload][uint32 strLen][header JSON]... data
    with open(asar_path, "rb") as f:
        asar = f.read()
    header_pickle_size = struct.unpack_from("<I", asar, 4)[0]
    header_str_len = struct.unpack_from("<I", asar, 12)[0]
    old_header_bytes = asar[16:16 + header_str_len]
    data_base = 8 + header_pickle_size
    header = json.loads(old_header_bytes.decode("utf-8"))

    node = header
    for part in TARGET:
        node = node.get("files", {}).get(part)
        if node is None:
            die("renderer.css not found in app.asar")

    def read_file(n: dict) -> bytes:
        start = data_base + int(n["offset"])
        return asar[start:start + n["size"]]

    original_css = read_file(node)
    css = original_css.decode("utf-8")
    was_patched = START in css
    si = css.find(START)
    if si >= 0:
        ei = css.find(END, si)
        css = css[:si] + (css[ei + len(END):] if ei >= 0 else "")
    if not remove:
        with open(css_path, "r", encoding="utf-8", newline="") as f:
            css += START + f.read() + END
    new_css = css.encode("utf-8")
    if new_css == original_css:
        print("Theme already up to date - nothing to do.")
        if restart and not upnote_pids(exe_path):
            os.startfile(exe_path)  # no restart needed, but make sure UpNote is open
        return

    # ---- rebuild asar data with recomputed offsets
    chunks = []
    offset = 0

    def walk(n: dict) -> None:
        nonlocal offset
        for child in n.get("files", {}).values():
            if "files" in child:
                walk(child)
                continue
            if child.get("unpacked") or "link" in child or "offset" not in child:
                continue
            if child is node:
                buf = new_css
                block_size = (child.get("integrity") or {}).get("blockSize") or 4 * 1024 * 1024
                blocks = [sha256(buf[i:i + block_size]) for i in range(0, len(buf), block_size)] or [sha256(b"")]
                child["integrity"] = {"algorithm": "SHA256", "hash": sha256(buf),
                                      "blockSize": block_size, "blocks": blocks}
                child["size"] = len(buf)
            else:
                buf = read_file(child)
            child["offset"] = str(offset)
            offset += len(buf)
            chunks.append(buf)

    walk(header)

    new_header_bytes = json.dumps(header, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    padded = (4 + len(new_header_bytes) + 3) // 4 * 4
    header_pickle = struct.pack("<II", padded, len(new_header_bytes)) + new_header_bytes
    header_pickle += b"\0" * (4 + padded - len(header_pickle))
    size_pickle = struct.pack("<II", 4, len(header_pickle))

    # ---- locate integrity hash inside UpNote.exe
    old_hash = sha256(old_header_bytes)
    new_hash = sha256(new_header_bytes)
    with open(exe_path, "rb") as f:
        exe = f.read()
    hash_pos = exe.find(('"value":"%s"' % old_hash).encode())
    if hash_pos < 0:
        die("asar integrity hash not found in UpNote.exe - unknown UpNote build, nothing changed.")
    del exe

    # ---- close UpNote before writing (its files are locked while it runs)
    if restart:
        close_upnote(exe_path)
    elif upnote_pids(exe_path):
        die("UpNote is running - close it first (or run without --no-restart).")

    # ---- backups of the pristine install (refreshed after each UpNote update)
    if not was_patched:
        shutil.copyfile(asar_path, asar_path + ".bak")
        shutil.copyfile(exe_path, exe_path + ".bak")
        print("Backed up original app.asar and UpNote.exe (*.bak).")

    tmp = asar_path + ".tmp"
    with open(tmp, "wb") as f:
        f.write(size_pickle)
        f.write(header_pickle)
        for c in chunks:
            f.write(c)
    os.replace(tmp, asar_path)
    with open(exe_path, "r+b") as f:
        f.seek(hash_pos + len('"value":"'))
        f.write(new_hash.encode())

    print("Custom theme removed." if remove else "Custom theme applied.")

    if restart:
        os.startfile(exe_path)


if __name__ == "__main__":
    main()
