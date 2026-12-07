#!/usr/bin/env bash
# m3e-gnome installer: Material 3 Expressive theme for GNOME. Runs as your user (no root), changes only your home
# directory, is idempotent, and is fully reversible with ./uninstall.sh.
#
#   ./install.sh [options]          (from a clone or an unpacked release)
#
# Options:
#   --dry-run             print what would be done, change nothing
#   -y, --yes             do not ask for confirmation (dependency install, uninstall)
#   --install-deps        install missing system packages with sudo (asks first)
#   --dark | --light      colour scheme to set (default: --dark); --keep-color-scheme leaves it unchanged
#   --cursor black|white  Googlebook cursor variant (default: black)
#   --no-extensions       do not install the companion GNOME Shell extensions
#   --extensions-only     install only the companion extensions
#   --extensions-dir DIR  use a local m3e-gnome-extensions checkout instead of fetching it
#   --skip STEP           skip a step (repeatable): gtk-theme icons cursor sounds font palette extensions
#   --no-session-check    do not require a running GNOME session (for packaging and tests)
#   --gdm                 also theme the GDM login screen (opt-in, uses sudo for that step only; see docs/gdm.md)
#   --gdm-only            only the GDM step (needs a previous full install: it reuses the palette engine)
#   --gdm-image FILE      seed colour and blurred background of the login screen (default: your dark wallpaper)
#   --gdm-force           let the GDM helper run on a GNOME Shell major it was not verified with
#   --uninstall           remove everything this installer installed (same as ./uninstall.sh)
#   --version, -h, --help
#
# See README.md. Backups of everything replaced: ~/.local/share/m3e-gnome/backup/<timestamp>/ (restore.sh).
# One line: curl -fsSL https://raw.githubusercontent.com/maximeallanic/m3e-gnome/main/install.sh | bash -s -- [options]
set -euo pipefail

# Release this script installs when it is piped into bash. Written by `scripts/release.sh pin`, never by hand.
RELEASE_VERSION="0.2.0"
RELEASE_SHA256="413e318f0bce347471a9c82308cefbccad8395928f701bbae3dc5619e7698f6e"

# One-line install (`curl ... | bash`): download the pinned release, check its SHA-256, run the installer it holds.
bootstrap() {
    local base=${M3E_RELEASE_BASE_URL:-https://github.com/maximeallanic/m3e-gnome/releases/download} file work status
    if [[ -z "$RELEASE_VERSION" || -z "$RELEASE_SHA256" ]]; then
        cat >&2 <<'EOT'
error: no release of m3e-gnome is pinned in this script yet, so there is nothing to download. Install from a clone:
    git clone https://github.com/maximeallanic/m3e-gnome.git && cd m3e-gnome && ./install.sh
EOT
        exit 1
    fi
    for cmd in curl tar sha256sum; do
        command -v "$cmd" >/dev/null || { echo "error: $cmd is required to download the release" >&2; exit 1; }
    done
    file="m3e-gnome-$RELEASE_VERSION.tar.gz"
    work=$(mktemp -d)
    echo "Downloading m3e-gnome $RELEASE_VERSION..."
    curl -fsSL --proto '=https,file' -o "$work/$file" "$base/v$RELEASE_VERSION/$file" ||
        { rm -rf -- "$work"; echo "error: could not download $base/v$RELEASE_VERSION/$file" >&2; exit 1; }
    if ! echo "$RELEASE_SHA256  $work/$file" | sha256sum -c --quiet - >/dev/null 2>&1; then
        rm -rf -- "$work"
        echo "error: the downloaded release does not match its pinned SHA-256: refusing to run it" >&2
        exit 1
    fi
    tar -xzf "$work/$file" -C "$work"
    status=0
    bash "$work/m3e-gnome-$RELEASE_VERSION/install.sh" "$@" || status=$?
    rm -rf -- "$work"
    exit "$status"
}
# Piped into bash there is no script file: bootstrap. (A copy that sits outside a tree is not a valid installer.)
if [[ -z "${BASH_SOURCE[0]:-}" || ! -f "${BASH_SOURCE[0]}" || ! -d "$(dirname -- "${BASH_SOURCE[0]}")/lib" ]]; then
    bootstrap "$@"
fi

REPO_ROOT="$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")"
LIB="$REPO_ROOT/lib"
# shellcheck source=lib/common.sh
source "$LIB/common.sh"
for f in pins manifest backup fetch matugen deps settings steps_theme steps_config steps_settings gdm_prepare gdm; do
    # shellcheck source=/dev/null
    source "$LIB/$f.sh"
done
if [[ -n "${M3E_PINS_FILE:-}" ]]; then
    # shellcheck source=/dev/null
    source "$M3E_PINS_FILE"
fi   # tests and packagers: redefine the pins
EXT_HELPER_PY="$LIB/enabled_extensions.py"

ALL_STEPS=(gtk-theme icons cursor sounds font palette extensions)
declare -A SELECTED=()
ASSUME_YES=0
INSTALL_DEPS=0
COLOR_SCHEME=dark
CURSOR_STYLE=black
EXTENSIONS_DIR=''
SESSION_CHECK=1
USER_THEME_MISSING=0
TARGET_GNOME=51
ONLY_EXTENSIONS=0
WANT_GDM=0
GDM_ONLY=0
SKIPPED=()

step_enabled() { [[ -n "${SELECTED[$1]:-}" ]]; }
usage() { sed -n '2,/^# See README/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//; /^See README/d'; }

parse_args() {
    local s
    while (($#)); do
        case "$1" in
            --dry-run) DRY_RUN=1 ;;
            -y|--yes) ASSUME_YES=1 ;;
            --install-deps) INSTALL_DEPS=1 ;;
            --dark) COLOR_SCHEME=dark ;;
            --light) COLOR_SCHEME=light ;;
            --keep-color-scheme) COLOR_SCHEME=keep ;;
            --cursor)
                (($# >= 2)) || die "--cursor needs black or white"
                [[ "$2" == black || "$2" == white ]] || die "--cursor expects black or white"
                CURSOR_STYLE="$2"; shift ;;
            --no-extensions) SKIPPED+=(extensions) ;;
            --extensions-only) ONLY_EXTENSIONS=1 ;;
            --extensions-dir) (($# >= 2)) || die "--extensions-dir needs a directory"; EXTENSIONS_DIR="$2"; shift ;;
            --skip)
                (($# >= 2)) || die "--skip needs a step name"
                [[ " ${ALL_STEPS[*]} " == *" $2 "* ]] || die "unknown step '$2' (steps: ${ALL_STEPS[*]})"
                SKIPPED+=("$2"); shift ;;
            --gdm) WANT_GDM=1 ;;
            --gdm-only) WANT_GDM=1; GDM_ONLY=1 ;;
            --gdm-image) (($# >= 2)) || die "--gdm-image needs a file"; GDM_IMAGE="$2"; shift ;;
            --gdm-force) GDM_FORCE=1 ;;
            --no-session-check) SESSION_CHECK=0 ;;
            --uninstall) exec bash "$REPO_ROOT/uninstall.sh" "${@:2}" ;;
            --version) echo "m3e-gnome $M3E_VERSION"; exit 0 ;;
            -h|--help) usage; exit 0 ;;
            *) die "unknown option: $1 (see --help)" ;;
        esac
        shift
    done
    for s in "${ALL_STEPS[@]}"; do SELECTED[$s]=1; done
    if ((ONLY_EXTENSIONS)); then
        for s in "${ALL_STEPS[@]}"; do [[ "$s" == extensions ]] || unset "SELECTED[$s]"; done
    fi
    for s in "${SKIPPED[@]}"; do unset "SELECTED[$s]"; done
    if ((GDM_ONLY)); then SELECTED=(); fi
    ((${#SELECTED[@]} || GDM_ONLY)) || die "nothing to install: every step is skipped"
}

finish() {
    local status=$?
    if ((! DRY_RUN)) && [[ -n "$BACKUP_DIR" ]]; then write_restore_script; fi
    cleanup_tmp
    exit "$status"
}

summary() {
    msg_step "Done"
    if ((DRY_RUN)); then msg_info "dry run: nothing was changed"; return 0; fi
    if ((GDM_ONLY)); then
        msg_info "Check:     ./verify.sh --gdm   (the user-level checks fail until a full ./install.sh has run)"
        msg_info "Undo:      ./uninstall.sh --gdm"
        return 0
    fi
    msg_info "Log out and back in: the Shell, the extensions and every GTK application load the theme at login."
    step_enabled palette && msg_info "Chrome: Settings > Appearance > Theme: \"GTK\" (otherwise it ignores the title bars)."
    ((USER_THEME_MISSING)) && msg_info "Then install the User Themes extension ($(user_theme_hint)) and re-run ./install.sh."
    msg_info "Check:     ./verify.sh"
    msg_info "Undo:      ./uninstall.sh   (backups of what was replaced: ${BACKUP_DIR:-none})"
    ((WARNINGS == 0)) || msg_info "$WARNINGS warning(s) above."
}

main() {
    parse_args "$@"
    # bash's own EUID, not `id`: before the session check, which under sudo's clean environment fails first and blames
    # the session instead of the real cause.
    ((EUID != 0)) || die "run this as your own user, not as root (no sudo in front): it changes your home directory, and the GDM step asks for sudo itself"
    init_paths
    ((DRY_RUN)) && msg_info "dry run: nothing will be changed"
    if ((GDM_ONLY)); then
        trap finish EXIT
        ((SESSION_CHECK)) && session_check
        step_gdm
        summary
        return 0
    fi
    msg_step "Checking the system"
    if ! check_deps; then
        if ((INSTALL_DEPS)); then
            install_deps
            check_deps || die "dependencies still missing"
        elif ((DRY_RUN)); then
            msg_warn "dependencies are missing (a real run would stop here)"
        else
            die "install the missing tools (command above), or run ./install.sh --install-deps"
        fi
    fi
    ((SESSION_CHECK)) && session_check
    m_init
    trap finish EXIT
    backup_init
    step_enabled gtk-theme && step_gtk_theme
    step_enabled icons && step_icons
    step_enabled cursor && step_cursor
    step_enabled sounds && step_sounds
    step_enabled font && step_font
    step_enabled palette && step_palette_files
    step_settings
    if step_enabled palette; then
        step_palette_render
        step_ptyxis
        step_palette_service
    fi
    step_enabled extensions && step_extensions
    ((WANT_GDM)) && step_gdm
    summary
}

main "$@"
