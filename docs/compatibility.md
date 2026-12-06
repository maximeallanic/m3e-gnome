# Compatibility

"Verified" means checked by the author on the stated setup (a real session, or the nested headless Shell used by the
benches in `dev/`). Anything else is "untested". The theme targets **GNOME Shell 51**; the move from 50 to 51 is
partly verified, as the table says line by line.

## Platform

| | Status | Notes |
|---|---|---|
| GNOME Shell 51.0: lock and login stylesheet, GDM helper | Verified | Login screen rendered by a nested Shell 51 in `gdm` mode over the stock 51 sheets; the helper run against the real 51 resource in a fake root. See [gdm.md](gdm.md) |
| GNOME Shell 51.0: the rest of the Shell stylesheet, GTK, icons | Verified on stock | Installed in a clean Debian testing container (stock GNOME Shell 51.0, GTK 4.22, libadwaita): the Shell loads the generated stylesheet as its user theme, and the GTK 3 and GTK 4 sheets parse without error. Nothing was tried on a real session, see below |
| GNOME Shell 51.0: companion extensions | Verified on stock | m3e-gnome-extensions 0.2.0 declares Shell 51; its three extensions reach the ACTIVE state in a headless stock Shell 51.0 |
| GNOME Shell 50 | Use m3e-gnome 0.1.0 | The lock and login rules now follow the widgets of 51; the GDM helper refuses 50 without `--gdm-force` |
| Other GNOME versions | Untested | The installer warns and continues; the extensions will not load on other Shell versions |
| Wayland session | Verified | Real session and nested headless Shell (1920x1080, 60 Hz, scale 1) |
| X11 session | Untested | |
| Fractional scaling, other refresh rates | Untested | Extension animation cost on real high-refresh or very wide displays was not measured |
| Debian | Verified | The installer's round trip was run on Debian (per CONTRIBUTING: only Debian was run for real; the round-trip test itself uses fake GNOME tools in a temporary home) |
| Ubuntu | Untested | Same package names as Debian |
| Fedora, Arch, openSUSE | Untested | Package names are checked as text only |
| x86_64 | Verified | matugen release binary |
| Other architectures | Unsupported by the installer as is | Build matugen 4.2.0 with cargo first |
| Non-default XDG directories | Unsupported | The matugen config uses `~/.config`, `~/.cache`, `~/.local/share` literally; the installer stops if `XDG_*_HOME` differs |
| Python | 3.9 or newer | The installer checks |

## Applications

| Application | Status | Notes |
|---|---|---|
| GTK 4 / libadwaita apps | Verified on Files (Nautilus), Settings, Calculator, Text Editor and Ptyxis | Restyled through `~/.config/gtk-4.0/gtk.css`; restart apps to pick up a new palette. Several app-specific fixes exist (Files column headers, Settings sidebar rows, Calculator display) |
| GTK 3 apps | Verified on Disks and a GTK 3 test client | Same look with values written out (GTK 3 has no CSS variables) |
| Ptyxis | Verified | `material` palette set on the default profile; active-tab colours with other palettes are a manual step |
| Chrome / Chromium | Verified on Chrome 154 | Needs *Appearance > Theme: GTK*. Toolbar and active tab stay dark in light mode. Page content is not themed. Title-bar buttons are within about 1 px of GTK's |
| Firefox | Untested | |
| Qt applications | Not themed | Qt decorations do not follow the CSS (title bar grey, no shadow). Colours of Qt widgets are not handled by this project |
| Flatpak applications | Untested | The installer does not configure Flatpak, see [installation](installation.md#flatpak-applications) |
| libdecor windows, mutter X11 frames | Partly | Title-bar geometry follows the CSS; shadows and bottom corners are drawn by libdecor or mutter |

## Shell and extensions

| Item | Status |
|---|---|
| Top bar, menus, quick settings, calendar, notifications, overview, app grid, dialogs, OSD, screenshot UI, on-screen keyboard | Verified in the nested Shell bench (dark and light) |
| Lock screen | Always dark. Its prompt shares the rules of the login prompt (verified on 51 in the login screen); the lock screen itself is not re-checked on 51 |
| GDM login screen | Opt-in (`--gdm`), GNOME Shell 51. Debian family verified in a fake root and a nested Shell; Fedora, Arch, Ubuntu untested on real systems; openSUSE needs a contributor. See [gdm.md](gdm.md) |
| Dash to Dock | Optional; restyled and its slide animation moved by `m3e-extensions`. The installer sets `apply-custom-theme` to false so the dock takes its surface from the theme |
| GSConnect | Its stylesheet hooks are in the extension stylesheet; behaviour not separately verified |
| Blur my Shell | Conflicts in principle (this theme uses tinted surfaces, no blur); the installer warns when it is enabled |
| Other third-party extensions | Untested; extensions that replace the same Shell methods as `m3e-motion` conflict |

## Quick settings tile titles

At the tile width the theme uses (198 px), some long titles are cut off. In the author's French session these were
"Partage de connexion" (Hotspot), "Mode puissance" (Power Mode) and "Rotation automatique" (Auto Rotate); making them
fit would need tiles about 259 px wide. This is an open decision (see [design notes](design-notes.md#decisions-to-validate)).
Titles are truncated, not overlapped. English titles were not measured.

## Languages

The theme draws no text and assumes no language. The Shell bench and the GTK bench take the locale as a parameter and
check text widths with Latin, CJK and Arabic strings. Only French and English desktops were looked at by eye.
