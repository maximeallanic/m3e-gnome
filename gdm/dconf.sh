# shellcheck shell=bash
# Greeter settings (icon theme, cursor, font, dark scheme) through a dconf database for the `gdm` profile, the way GDM
# documents it. Our database is added to the profile without replacing the distribution's. Requires common.sh.

DCONF_DB_NAME=m3e-gdm
PROFILE_LOGICAL=/etc/dconf/profile/gdm
DB_DIR_LOGICAL=/etc/dconf/db/m3e-gdm.d
DB_FILE_LOGICAL=/etc/dconf/db/m3e-gdm

conf_get() { sed -n "s/^$1=//p" "$2" | head -n1; }

# The profile we install: the base profile (the /etc one if there is one, else the distribution's under /usr/share, else
# the upstream default) with `system-db:m3e-gdm` right after the leading user-db lines. The base is kept in the state
# directory on the first run so that re-running regenerates the same thing.
profile_base() {
    local keep=$STATE/dconf-profile.base
    if [[ -f "$keep" ]]; then cat -- "$keep"
    elif [[ -f "$(rp "$PROFILE_LOGICAL")" ]] && ! m_has F "$PROFILE_LOGICAL"; then cat -- "$(rp "$PROFILE_LOGICAL")"
    elif [[ -f "$(rp /usr/share/dconf/profile/gdm)" ]]; then cat -- "$(rp /usr/share/dconf/profile/gdm)"
    else printf 'user-db:user\nsystem-db:gdm\nfile-db:/usr/share/gdm/greeter-dconf-defaults\n'; fi
}

profile_compose() { # base on stdin
    awk -v db="system-db:$DCONF_DB_NAME" '
        { lines[++n] = $0 }
        END {
            last = 0
            for (i = 1; i <= n; i++) { if (lines[i] ~ /^user-db:/) last = i; if (lines[i] == db) have = 1 }
            if (have) { for (i = 1; i <= n; i++) print lines[i]; exit }
            for (i = 1; i <= last; i++) print lines[i]
            print db
            for (i = last + 1; i <= n; i++) print lines[i]
        }'
}

# Extensions the greeter should enable. The helper never installs or runs user code: the extension must already be
# installed by root (a package or a root install), and every path of it must be root-owned and not writable by others,
# otherwise an enabled-extensions key would point the login screen at code a user can change.
EXT_DIRS_LOGICAL=(/usr/local/share/gnome-shell/extensions /usr/share/gnome-shell/extensions)

# The owner a trusted file must have. Root, except in the test seam where the helper cannot be root and the fixtures
# belong to the test user (same convention as the trust check of the helper directory in m3e-gdm).
ext_trusted_uid() { if [[ -n "$ROOT" ]]; then id -u; else echo 0; fi; }

ext_find() { # uuid -> prints the logical directory of the first install found
    local base
    for base in "${EXT_DIRS_LOGICAL[@]}"; do
        if [[ -e "$(rp "$base/$1")" || -L "$(rp "$base/$1")" ]]; then printf '%s' "$base/$1"; return 0; fi
    done
    return 1
}

ext_check() { # uuid : dies unless the extension is safe to enable on the login screen
    local u=$1 dir real uid bad
    dir=$(ext_find "$u") || die "extensions: '$u' is not installed under ${EXT_DIRS_LOGICAL[*]} (install it as root first)"
    real=$(rp "$dir")
    uid=$(ext_trusted_uid)
    [[ -d "$real" && ! -L "$real" ]] || die "extensions: $dir is not a plain directory"
    # Every folder above it up to / (as trust_check does for the helper): a writable one lets its owner swap the tree.
    local up=$dir
    while up=$(dirname -- "$up"); do
        [[ -z "$(find "$(rp "$up")" -maxdepth 0 \( -type l -o -not -user "$uid" -o -perm /022 \) -print -quit)" ]] ||
            die "extensions: $up must be owned by root and not group/world-writable (the extension is under it)"
        [[ "$up" != / ]] || break
    done
    bad=$(find "$real" \( -type l -o -not -user "$uid" -o -perm /022 \) -print -quit)
    [[ -z "$bad" ]] || die "extensions: ${bad#"$ROOT"} must be a plain entry owned by root and not group/world-writable"
    [[ -f "$real/metadata.json" ]] || die "extensions: $dir/metadata.json is missing"
    python3 -I -B - "$real/metadata.json" <<'PY' || die "extensions: $dir/metadata.json does not list the gdm session mode"
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    modes = json.load(f).get("session-modes", [])
sys.exit(0 if isinstance(modes, list) and "gdm" in modes else 1)
PY
}

ext_list() { conf_get extensions "$1/greeter.conf"; }

extensions_check() { # staged-data-dir : validates every extension named by its greeter.conf
    local list u
    list=$(ext_list "$1")
    [[ -n "$list" ]] || return 0
    local -a uuids
    IFS=, read -ra uuids <<<"$list"
    for u in "${uuids[@]}"; do ext_check "$u"; done
}

# The same check for the user's directory, which root never reads itself: ingest.py validates it and prints the list.
extensions_check_source() { # source-dir
    local list u
    list=$(python3 -I -B "$HERE/ingest.py" extensions "$1") || die "the input data was refused"
    while IFS= read -r u; do [[ -z "$u" ]] || ext_check "$u"; done <<<"$list"
}

ext_keyfile() { # data-dir : the [org/gnome/shell] section, or nothing without the key
    local list u out='' sep=''
    list=$(ext_list "$1")
    [[ -n "$list" ]] || return 0
    local -a uuids
    IFS=, read -ra uuids <<<"$list"
    for u in "${uuids[@]}"; do out+="$sep'$u'"; sep=', '; done
    printf '\n[org/gnome/shell]\nenabled-extensions=[%s]\n' "$out"
}

dconf_apply() { # staged-data-dir
    local data=$1 icon cursor font w base
    extensions_check "$data"
    icon=$(conf_get icon_theme "$data/greeter.conf"); cursor=$(conf_get cursor_theme "$data/greeter.conf")
    font=$(conf_get font_name "$data/greeter.conf")
    make_work; w=$REPLY
    # A dry run names the files below and writes none of them, so it composes nothing: the installer computes its plan
    # as the user, before sudo, and on a system that is already themed the kept base is readable by root only.
    if ((! DRY_RUN)); then
        base=$(profile_base)
        if [[ ! -f "$STATE/dconf-profile.base" ]]; then
            printf '%s\n' "$base" >"$STATE/dconf-profile.base"; chmod 600 -- "$STATE/dconf-profile.base"
        fi
        printf '%s\n' "$base" | profile_compose >"$w/profile"
        cat >"$w/keyfile" <<EOT
# Managed by m3e-gnome (m3e-gdm). Edit the staged data instead: this file is rewritten.
[org/gnome/desktop/interface]
icon-theme='$icon'
cursor-theme='$cursor'
font-name='$font'
color-scheme='prefer-dark'

[org/gnome/login-screen]
logo=''
EOT
        ext_keyfile "$data" >>"$w/keyfile"
    fi
    claim_dest "$PROFILE_LOGICAL"
    put_atomic "$w/profile" "$PROFILE_LOGICAL" 644
    ensure_dir "$DB_DIR_LOGICAL"
    put_atomic "$w/keyfile" "$DB_DIR_LOGICAL/00-m3e-gdm" 644
    dconf_compile
}

dconf_compile() {
    # `dconf update` compiles every /etc/dconf/db/*.d; compiling only ours is the same operation for our database.
    m_has F "$DB_FILE_LOGICAL" || m_add F "$DB_FILE_LOGICAL"
    run dconf compile "$(rp "$DB_FILE_LOGICAL")" "$(rp "$DB_DIR_LOGICAL")"
}
