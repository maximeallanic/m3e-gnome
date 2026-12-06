# shellcheck shell=bash
# Pinned upstream sources. Every git source is fetched at an exact commit (and verified), every download is checked
# against a sha256. Last re-checked 2026-10-05: all commits fetchable, all checksums match.
# A test or a packager may point M3E_PINS_FILE at a file that redefines these variables.

# GTK 3/4 + Shell base theme (GPL-3.0-or-later). Cloned at install time, never redistributed here.
MATGNOME_URL=https://github.com/SakibShahariar/material-gnome-theme.git
MATGNOME_REV=9dce9f6bbb17cd9eb545f7c6c994df4c945a8dc1      # 2026-09-28

# Papirus icon theme (GPL-3.0): coloured icons and folders; papirus-folders (MIT) recolours the folders.
PAPIRUS_URL=https://github.com/PapirusDevelopmentTeam/papirus-icon-theme.git
PAPIRUS_REV=bf539287ef5dc18529424a02cccee76175920a6f        # 2026-09-21
FOLDERS_URL=https://github.com/PapirusDevelopmentTeam/papirus-folders.git
FOLDERS_REV=0f838ee5679229e3a3e97e3b333c222c9e9615b4        # 2025-05-28

# Materia sound theme (GPL-3.0), built with meson into a staging directory.
MATERIA_URL=https://github.com/nana-4/materia-sound-theme.git
MATERIA_REV=10d30e9a01af4dec6a9cf94317c9536fec5a24f4        # 2020-05-30

# Companion GNOME Shell extensions.
# Pinned to the commit this version of the theme was tested with (update it at each release).
EXT_URL=https://github.com/maximeallanic/m3e-gnome-extensions.git
EXT_REV=34f038036c5a38ee7cc9ebff2d86469d64612d90

# Roboto, variable font (SIL OFL 1.1) from google/fonts.
FONT_BASE=https://raw.githubusercontent.com/google/fonts/1c627bfa375fc51cf86fabeca4f6e08a95f0aa5c/ofl/roboto
FONT_FILE='Roboto[wdth,wght].ttf'
FONT_URL_NAME='Roboto%5Bwdth%2Cwght%5D.ttf'
FONT_SHA256=d7598e12c5dbef095ff8272cfc55da0250bd07fbdecbac8a530b9b277872a134
FONT_OFL_SHA256=061402327a96aadb0bfb694a960ed289ecd38d383e396243831ab81feb109c41
FONT_DIRNAME=RobotoVariable

# matugen (GPL-2.0): template engine. Release binaries exist for x86_64 only; other architectures build from source
# (cargo install matugen --version "$MATUGEN_VERSION" --locked). Versions >= MATUGEN_MIN_VERSION (same major) are
# accepted when already installed.
MATUGEN_VERSION=4.2.0
MATUGEN_MIN_VERSION=4.2.0
MATUGEN_URL_X86_64=https://github.com/InioX/matugen/releases/download/v4.2.0/matugen-4.2.0-x86_64.tar.gz
MATUGEN_SHA256_X86_64=a2e3b50e49ed6439999ba3c252ed04fabd98ee4e9d12e5e5dff2e66370569751
