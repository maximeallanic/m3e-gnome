#!/usr/bin/env python3
"""Regenerates the style sources of this repository from the author's private theme tree.

The private tree builds its stylesheets from `@{token}` fragments with its own contract tool (contract/build.py). This
script renders the fragments that belong in a public copy through that same tool, drops what is specific to one
machine, and writes the result in this repository's layout:

  theme/shell/m3e-shell/NN-*.css           Shell parts (matugen templates), one per private fragment
  theme/shell/m3e-extensions-template.css  third-party extension rules (Dash to Dock, GSConnect)
  theme/overrides/m3e-gtk{3,4}.css, window-buttons-gtk{3,4}.css, no-bold-gtk{3,4}.css and the matugen templates
  theme/matugen/config.toml (its Shell part list), palette.json
  tools/material-palette/                  the palette engine

Usage: scripts/sync-from-private.py --private DIR/theme-material [--check]

Nothing here runs at install time; it is a maintainer tool. Review `git diff` after a run: the privacy filter below
is a safety net, not a substitute for reading the result.
"""
import argparse
import importlib
import re
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]

# Private fragments that ship (file names of shell/src, shell/src-extensions and overrides/src/*). Everything else is
# left out: it styles a private extension (insert panel, launcher, shelf, tablet mode) or a machine-specific tile.
SHELL_PARTS = """00-base 01-stage 10-top-bar 11-status-bar-battery 12-top-bar-2 20-menus 30-quick-settings-panel
31-quick-settings-tiles 32-sliders 33-tile-menu 34-system-buttons 35-switches 36-background-apps 40-calendar
41-world-clocks-weather 50-notifications 60-overview-search 61-search-results 62-app-grid 63-window-previews
64-overview-dash 70-dialogs 71-osd 72-alt-tab-workspaces 73-tooltips 80-lock-gdm 81-screenshot 82-osk 83-lock-screen
86-state-feedback 87-focus-ring 90-extensions-provisional 99-no-bold""".split()
EXTENSION_PARTS = ["00-base", "10-dash-to-dock", "30-gsconnect", "95-focus-ring"]
# 55-loading-spinner needs the patched GtkSpinner; the private build drops it when its token is false, as here.
GTK4_PARTS = None   # every fragment but the ones below
GTK_LEFT_OUT = {"55-loading-spinner"}

# A comment or a rule that matches one of these never reaches this repository. The patterns that name the author's own
# machine, accounts and private features are not kept here: pass them in a file with --deny (one regular expression per
# line, outside the repository).
GENERIC_DENY = (r"/home/|docs/\d|owner|composants/|mouvement/|post-install|local-patches|barre-etat|batterie\.js|animer\.js"
                r"|qsScroll|calendarCards|insert-panel|m3e-shelf")
DENY = re.compile(GENERIC_DENY, re.I)
DENY_RULE = re.compile(r"ombres|insert-panel|m3e-shelf|\.m3e-launcher", re.I)
LEAK = re.compile(GENERIC_DENY, re.I)
FRENCH = re.compile(r"[àâçéèêëîïôùûœ]|\b(le|la|les|des|une|pour|avec|sans|dans)\b", re.I)
COMMENT = re.compile(r"/\*.*?\*/", re.S)


def scrub_comments(text):
    """Drop every comment that names something private or is not English, keep the others as they are."""
    def keep(m):
        c = m.group(0)
        return "" if DENY.search(c) or FRENCH.search(c) else c
    out = COMMENT.sub(keep, text)
    return re.sub(r"\n[ \t]*\n(?:[ \t]*\n)+", "\n\n", out)


def split_blocks(text):
    """Top-level (prefix, body) pieces of a stylesheet; matugen `{{ }}` and `{% %}` are atoms, not braces."""
    pieces, depth, start, i = [], 0, 0, 0
    n = len(text)
    while i < n:
        two = text[i:i + 2]
        if two in ("{{", "{%"):
            close = "}}" if two == "{{" else "%}"
            j = text.find(close, i)
            i = (j + 2) if j >= 0 else n
            continue
        ch = text[i]
        if text.startswith("/*", i):
            j = text.find("*/", i)
            i = (j + 2) if j >= 0 else n
            continue
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                pieces.append(text[start:i + 1])
                start = i + 1
        i += 1
    if text[start:].strip():
        pieces.append(text[start:])
    return pieces


def drop_private_rules(text):
    kept = []
    for piece in split_blocks(text):
        head = COMMENT.sub("", piece.split("{", 1)[0])
        if DENY_RULE.search(head):
            continue
        kept.append(piece)
    return "".join(kept)


# French identifiers of the private extensions that the public ones spell in English.
RENAMES = ((":m3e-premier", ":m3e-first"), (":m3e-dernier", ":m3e-last"))


def clean(text):
    out = scrub_comments(drop_private_rules(text)).strip("\n") + "\n"
    for old, new in RENAMES:
        out = out.replace(old, new)
    return out


def contract_of(private):
    sys.path.insert(0, str(private / "contract"))
    emit = importlib.import_module("emit")
    load = importlib.import_module("load")
    contract = load.Contract.from_dir(private / "contract" / "tokens", private / "m3e-reference" / "m3e-tokens.json")
    errors = contract.validate()
    if errors:
        sys.exit("private contract does not validate:\n" + "\n".join(errors))
    return emit, contract


def render(emit, contract, dialect, src, name):
    f = src / f"{name}.css"
    text = f.read_text(encoding="utf-8")
    m = re.match(r"/\* @if ([\w.-]+) \*/\n", text)
    if m:
        if not contract.resolve(m.group(1)).value:
            return None
        text = text[m.end():]
    return emit.expand(text, contract, dialect, filename=str(f))


def status_bar_battery(text):
    """The only rule of the private status-bar sheet that the public extension reads (battery pill height and low colour).
    The private extension spells its properties in French; the charging colours are fixed in the public extension's own sheet."""
    m = re.search(r"#panel \.barre-etat-batterie \{.*?\n\}\n", text, re.S)
    if not m:
        sys.exit("11-status-bar-battery: the battery rule is not where the sync expects it")
    rule = m.group(0).replace(".barre-etat-batterie", ".status-bar-battery")
    rule = rule.replace("-barre-etat-hauteur", "-status-bar-height").replace("-barre-etat-faible", "-status-bar-low")
    return ("/* Height and low-battery colour of the status-bar extension's battery pill (read by its battery.js). */\n" + rule)


def fragment_names(src):
    return sorted(p.stem for p in src.glob("[0-9][0-9]-*.css"))


def write(path, text, written):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    written.append(path)


def sync_shell(private, emit, contract, written):
    out = REPO / "theme/shell/m3e-shell"
    for old in out.glob("*.css"):
        old.unlink()
    names = []
    for name in SHELL_PARTS:
        text = render(emit, contract, "st", private / "shell/src", name)
        if text is None:
            continue
        if name == "11-status-bar-battery":
            text = status_bar_battery(text)
        write(out / f"{name}.css", clean(text), written)
        names.append(name)
    parts = []
    for name in EXTENSION_PARTS:
        text = render(emit, contract, "st", private / "shell/src-extensions", name)
        if text:
            parts.append(text)
    header = ("/* M3E rules for third-party extensions (Dash to Dock, GSConnect), a matugen template. Generated from the\n"
              "   author's token sources by scripts/sync-from-private.py; edit those, not this file. */\n")
    write(REPO / "theme/shell/m3e-extensions-template.css", header + clean("\n".join(parts)), written)
    return names


def sync_gtk(private, emit, contract, written):
    out = REPO / "theme/overrides"
    for old in list(out.glob("m3e-gtk*.css")) + list(out.glob("window-buttons-*.css")) + list(out.glob("no-bold-*.css")):
        old.unlink()
    for dialect, folder, target in (("gtk4", "gtk4", "m3e-gtk4.css"), ("gtk3", "gtk3", "m3e-gtk3.css"),
                                    ("gtk4", "window-buttons-gtk4", "window-buttons-gtk4.css"),
                                    ("gtk3", "window-buttons-gtk3", "window-buttons-gtk3.css")):
        src = private / "overrides/src" / folder
        parts = []
        for name in fragment_names(src):
            if name in GTK_LEFT_OUT:
                continue
            text = render(emit, contract, dialect, src, name)
            if text:
                parts.append(text)
        write(out / target, clean("\n".join(parts)), written)
    for private_name, name in (("sans-gras.css", "no-bold-gtk3.css"), ("sans-gras-gtk4.css", "no-bold-gtk4.css")):
        write(out / name, clean((private / "overrides" / private_name).read_text(encoding="utf-8")), written)
    for private_name, name in (("point-evenement.svg.template", "event-dot.svg.template"),
                               ("point-evenement-estompe.svg.template", "event-dot-dimmed.svg.template"),
                               ("point-evenement-aujourdhui.svg.template", "event-dot-today.svg.template"),
                               ("chrome-gtk4.template", "chrome-gtk4.template"),
                               ("ptyxis-material.palette", "ptyxis-material.palette"),
                               ("gnome-accent.template", "gnome-accent.template"),
                               ("m3e-point-radio-symbolic.svg", "m3e-point-radio-symbolic.svg")):
        shutil.copyfile(private / "overrides" / private_name, out / name)


def sync_config(names, written):
    """The Shell part list of theme/matugen/config.toml, between its two markers."""
    path = REPO / "theme/matugen/config.toml"
    text = path.read_text(encoding="utf-8")
    start = text.index("[templates.shell-00-base]")
    end = text.index("# --- Extensions stylesheet")
    blocks = []
    for i, name in enumerate(names):
        key = f"shell-{name}"
        block = (f'[templates.{key}]\ninput_path  = "~/.config/m3e-gnome/shell/{name}.css"\n'
                 f'output_path = "~/.cache/m3e-gnome/shell/{name}.css"\nindex = {10 + i}\n')
        if i == len(names) - 1:
            cat = " ".join(f'"$HOME/.cache/m3e-gnome/shell/{n}.css"' for n in names)
            block += ("post_hook = 'mkdir -p \"$HOME/.themes/M3E-Shell/gnome-shell\" && cat " + cat +
                      " > \"$HOME/.themes/M3E-Shell/gnome-shell/gnome-shell.css\"'\n")
        blocks.append(block)
    write(path, text[:start] + "\n".join(blocks) + "\n" + text[end:], written)


def sync_palette(private, written):
    src = private / "outils/material-palette"
    dst = REPO / "tools/material-palette"
    for name in ("palette.mjs", "material-tint.mjs", "terminal-ansi.mjs", "materials.json", "package.json",
                 "package-lock.json", "build.sh"):
        text = (src / name).read_text(encoding="utf-8")
        # References to the author's private notes (docs/NN-...) mean nothing here: cut them out of the comments.
        text = re.sub(r" See docs/[\w.-]+(?: § [\w ]+)?\.", "", text)
        text = re.sub(r", (?:decision D\d of )?docs/\d+(?: D\d)?(?= *[:)])", "", text)
        text = re.sub(r"\(terminal, docs/\d+ § \w+\)", "(terminal)", text)
        write(dst / name, text, written)
        if name == "build.sh":
            (dst / name).chmod(0o755)
    shutil.copyfile(private / "matugen/palette.json", REPO / "theme/matugen/palette.json")


def load_deny(path):
    """Add the patterns of the --deny file to the comment filter, the rule filter and the final leak scan."""
    global DENY, DENY_RULE, LEAK
    extra = [ln.strip() for ln in Path(path).read_text(encoding="utf-8").splitlines() if ln.strip() and not ln.startswith("#")]
    DENY = re.compile("|".join([GENERIC_DENY] + extra), re.I)
    DENY_RULE = re.compile("|".join([DENY_RULE.pattern] + extra), re.I)
    LEAK = re.compile("|".join([GENERIC_DENY] + extra), re.I)


def leaks(paths):
    found = []
    for p in paths:
        if p.suffix not in (".css", ".template", ".palette", ".svg", ".toml", ".mjs", ".json", ".sh"):
            continue
        for n, line in enumerate(p.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            if LEAK.search(line):
                found.append(f"{p.relative_to(REPO)}:{n}: {line.strip()[:120]}")
    return found


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--private", required=True, type=Path, help="the private theme-material directory")
    ap.add_argument("--deny", type=Path, help="file of extra patterns (one regular expression per line) that must not "
                    "appear in any comment or rule that is written; the run fails when one is left in the output")
    a = ap.parse_args()
    if a.deny:
        load_deny(a.deny)
    private = a.private.resolve()
    emit, contract = contract_of(private)
    written = []
    names = sync_shell(private, emit, contract, written)
    sync_gtk(private, emit, contract, written)
    sync_config(names, written)
    sync_palette(private, written)
    found = leaks(written)
    print(f"{len(written)} files written")
    if found:
        print("PRIVATE-LOOKING LINES (fix the filter, then rerun):", *found, sep="\n  ")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
