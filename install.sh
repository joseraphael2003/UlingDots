#!/usr/bin/env bash
# UlingDots installer: links the configs, copies the fonts, seeds private files,
# builds the plugins and offers the pacman hook. Safe to run again.
# Usage: ~/.local/share/uling-dots/install.sh [--no-packages] [--yes]
#        ~/.local/share/uling-dots/install.sh --uninstall [--yes]
set -euo pipefail

HOME=${HOME:?HOME is not set}
INSTALL="$HOME/.local/share/uling-dots"
CONFIG="$HOME/.config/uling-dots"
STATE="$HOME/.local/state/uling-dots"
RECORD="$STATE/installed"
HYPR_LINK="$HOME/.config/hypr"
HYPR_TARGET="$INSTALL/hypr"
UWSM_LINK="$HOME/.config/uwsm"
UWSM_TARGET="$INSTALL/hypr/uwsm"
FONTS_DIR="$HOME/.local/share/fonts/uling-dots"
DESKTOP_ENTRY="$HOME/.local/share/applications/uling-dots-settings.desktop"
SERVICE_MENU_DIR="$HOME/.local/share/kio/servicemenus"
SERVICE_MENU="$SERVICE_MENU_DIR/uling-dots-wallpaper.desktop"
SERVICE_MENU_TARGET="$INSTALL/hypr/dolphin/uling-dots-wallpaper.desktop"
CONFIG_SETTINGS="$CONFIG/settings.json"
CONFIG_HYPR_SETTINGS="$CONFIG/hypr-settings.lua"
LIB_DIR="$HOME/.local/lib/uling-dots"
CACHE_DIR="$HOME/.cache/uling-dots"
WALLPAPER_JSON="$STATE/wallpaper.json"
WALLPAPER_LINK="$STATE/wallpaper-current"
WALLPAPER_IMAGE="$INSTALL/shell/assets/wallpaper/uling-dots.png"
PACKAGES="$INSTALL/packages.txt"
HOOK_PATH="/etc/pacman.d/hooks/uling-dots.hook"
HOOK_BACKUP="$HOOK_PATH.before-uling-dots"

NO_PACKAGES=0
YES=0
UNINSTALL=0

usage() {
    cat <<'EOF'
Usage: install.sh [--no-packages] [--yes]
       install.sh --uninstall [--yes]

  --no-packages  List missing packages, install none, never call sudo.
  --yes          Answer yes to package, build and hook questions.
  --uninstall    Remove what the installer created and restore backups;
                 keep ~/.config/uling-dots.
EOF
}

die() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }
warn() { printf 'Warning: %s\n' "$*" >&2; }
say() { printf '%s\n' "$*"; }

ask() { # prompt default(y|n)
    local prompt=$1 default=${2:-y} reply
    if (( YES )); then
        return 0
    fi
    if [[ $default == y ]]; then
        printf '%s [Y/n] ' "$prompt"
    else
        printf '%s [y/N] ' "$prompt"
    fi
    IFS= read -r reply || reply=""
    reply=${reply,,}
    [[ -n $reply ]] || reply=$default
    [[ $reply == y || $reply == yes ]]
}

while (($#)); do
    case $1 in
        --no-packages) NO_PACKAGES=1 ;;
        --yes) YES=1 ;;
        --uninstall) UNINSTALL=1 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done

check_root() {
    [[ ${EUID:-$(id -u)} -ne 0 ]] || die "Do not run as root. Run install.sh as your user; it asks for sudo when needed."
}

is_arch() {
    local id="" like=""
    [[ -f /etc/arch-release ]] && return 0
    if [[ -r /etc/os-release ]]; then
        id=$(sed -n 's/^ID=//p' /etc/os-release | head -n 1 | tr -d '"')
        like=$(sed -n 's/^ID_LIKE=//p' /etc/os-release | head -n 1 | tr -d '"')
    fi
    [[ $id == arch || " $like " == *" arch "* ]]
}

check_arch() {
    is_arch || die "UlingDots supports Arch Linux and Arch-based systems only."
    command -v pacman >/dev/null 2>&1 || die "pacman is required to install packages."
}

check_location() {
    local here want
    here=$(realpath -- "$(dirname -- "${BASH_SOURCE[0]}")")
    want=$(realpath -m -- "$INSTALL")
    [[ $here == "$want" ]] || die "Run install.sh from $INSTALL (that is where the desktop looks):
  git clone https://github.com/joseraphael2003/UlingDots.git ~/.local/share/uling-dots
  ~/.local/share/uling-dots/install.sh"
}

check_xdg() {
    local xdg=${XDG_CONFIG_HOME-}
    [[ -z $xdg ]] && return 0
    [[ $(realpath -m -- "$xdg") == "$(realpath -m -- "$HOME/.config")" ]] || die "XDG_CONFIG_HOME is set to $xdg, but UlingDots expects $HOME/.config. Unset XDG_CONFIG_HOME and run install.sh again."
}

# --- packages -----------------------------------------------------------------------------

declare -a SEC_ORDER=()
declare -A SEC_LIST=() PKG_REASON=()
declare -a MISSING_REQUIRED=()
declare -A MISSING_OPTIONAL=()

parse_packages() {
    local section="" line name reason
    [[ -f $PACKAGES ]] || die "Missing $PACKAGES; is this a complete UlingDots clone?"
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line#"${line%%[![:space:]]*}"}
        line=${line%"${line##*[![:space:]]}"}
        [[ -z $line || $line == \#* ]] && continue
        if [[ $line =~ ^\[(.+)\]$ ]]; then
            section=${BASH_REMATCH[1]}
            if [[ -z ${SEC_LIST[$section]+x} ]]; then
                SEC_ORDER+=("$section")
                SEC_LIST[$section]=""
            fi
            continue
        fi
        [[ -n $section ]] || die "packages.txt: line outside a section: $line"
        if [[ $line =~ ^([A-Za-z0-9@._+-]+)[[:space:]]+([^[:space:]].*)$ ]]; then
            name=${BASH_REMATCH[1]}
            reason=${BASH_REMATCH[2]}
            PKG_REASON["$name"]=$reason
            SEC_LIST["$section"]+="$name"$'\n'
        else
            die "packages.txt: cannot read line: $line"
        fi
    done < "$PACKAGES"
    [[ ${SEC_ORDER[0]-} == required ]] || die "packages.txt: the first section must be [required]."
}

pkg_installed() { pacman -Q -- "$1" >/dev/null 2>&1; }

has_terminal() {
    local p
    for p in foot ghostty kitty alacritty konsole; do
        pkg_installed "$p" && return 0
    done
    return 1
}

has_nvidia() {
    local dir vendor class
    for dir in /sys/bus/pci/devices/*; do
        [[ -r $dir/vendor && -r $dir/class ]] || continue
        vendor=$(<"$dir/vendor")
        class=$(<"$dir/class")
        if [[ $vendor == 0x10de && $class == 0x03* ]]; then
            return 0
        fi
    done
    return 1
}

compute_missing() {
    local sec pkg
    for sec in "${SEC_ORDER[@]}"; do
        if [[ $sec == "NVIDIA stats" ]] && ! has_nvidia; then
            continue
        fi
        while IFS= read -r pkg; do
            [[ -n $pkg ]] || continue
            if [[ $sec == required && $pkg == foot ]] && has_terminal; then
                continue
            fi
            pkg_installed "$pkg" && continue
            if [[ $sec == required ]]; then
                MISSING_REQUIRED+=("$pkg")
            else
                MISSING_OPTIONAL["$sec"]+="$pkg"$'\n'
            fi
        done <<< "${SEC_LIST[$sec]}"
    done
}

print_missing() {
    local pkg sec first=1
    if ((${#MISSING_REQUIRED[@]})); then
        say "Missing required packages:"
        for pkg in "${MISSING_REQUIRED[@]}"; do
            printf '  %-34s %s\n' "$pkg" "${PKG_REASON[$pkg]}"
        done
        first=0
    fi
    for sec in "${SEC_ORDER[@]}"; do
        [[ $sec == required || -z ${MISSING_OPTIONAL[$sec]-} ]] && continue
        if ((first)); then
            say "Missing optional packages (by feature):"
            first=0
        fi
        say "  [$sec]"
        local line=()
        while IFS= read -r pkg; do
            if [[ -n $pkg ]]; then line+=("$pkg"); fi
        done <<< "${MISSING_OPTIONAL[$sec]}"
        for pkg in "${line[@]}"; do
            printf '    %-32s %s\n' "$pkg" "${PKG_REASON[$pkg]}"
        done
        printf '    install: sudo pacman -S --needed %s\n' "${line[*]}"
    done
    if ((first)); then
        say "All packages from packages.txt are installed."
    fi
}

install_packages() {
    local -a opts=() opt_pkgs=() line=()
    local sec pkg has_optional=0
    parse_packages
    compute_missing
    print_missing
    if (( NO_PACKAGES )); then
        if ((${#MISSING_REQUIRED[@]})); then
            die "Missing required packages (listed above). Install them and run install.sh again, or drop --no-packages."
        fi
        say "Skipped package installation (--no-packages)."
        return 0
    fi
    command -v sudo >/dev/null 2>&1 || die "sudo is required to install packages (or run with --no-packages)."
    (( YES )) && opts+=(--noconfirm)
    if ((${#MISSING_REQUIRED[@]})); then
        if ask "Install the missing required packages now?" y; then
            say "Installing required packages: ${MISSING_REQUIRED[*]}"
            sudo pacman -S --needed "${opts[@]}" "${MISSING_REQUIRED[@]}" || die "Package installation failed. Install the required packages and run install.sh again."
        else
            warn "Required packages are still missing; the desktop may not start."
        fi
    fi
    has_optional=0
    for sec in "${SEC_ORDER[@]}"; do
        [[ $sec == required || -z ${MISSING_OPTIONAL[$sec]-} ]] && continue
        has_optional=1
    done
    ((has_optional)) || return 0
    if ((YES)); then
        say "Optional packages were not installed (--yes installs required packages only). Install any you want with the commands above."
        return 0
    fi
    for sec in "${SEC_ORDER[@]}"; do
        [[ $sec == required || -z ${MISSING_OPTIONAL[$sec]-} ]] && continue
        line=()
        while IFS= read -r pkg; do
            if [[ -n $pkg ]]; then line+=("$pkg"); fi
        done <<< "${MISSING_OPTIONAL[$sec]}"
        if ask "Install the [$sec] packages (${line[*]})?" n; then
            opt_pkgs+=("${line[@]}")
        fi
    done
    if ((${#opt_pkgs[@]})); then
        say "Installing optional packages: ${opt_pkgs[*]}"
        sudo pacman -S --needed "${opts[@]}" "${opt_pkgs[@]}" || warn "Optional package installation failed; continuing without them."
    else
        say "Skipped optional packages; the commands above install them later."
    fi
}

check_hyprland_version() {
    local line major minor
    if ! command -v Hyprland >/dev/null 2>&1; then
        die "Hyprland is not installed. Install the required packages (hyprland 0.57 or newer) and run install.sh again."
    fi
    line=$(Hyprland --version 2>/dev/null | head -n 1 || true)
    if [[ ! $line =~ ^Hyprland\ ([0-9]+)\.([0-9]+) ]]; then
        die "Could not read the Hyprland version. Hyprland 0.57 or newer is required."
    fi
    major=${BASH_REMATCH[1]}
    minor=${BASH_REMATCH[2]}
    if ((major == 0 && minor < 57)); then
        die "Hyprland $major.$minor is older than 0.57. Update Hyprland and run install.sh again."
    fi
}

has_dolphin() {
    local dir
    local -a dirs=()
    IFS=: read -ra dirs <<< "${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    for dir in "${dirs[@]}"; do
        [[ -n $dir && -f $dir/applications/org.kde.dolphin.desktop ]] && return 0
    done
    return 1
}

# --- record -------------------------------------------------------------------------------

declare -A REC_KIND=() REC_STATE=() REC_BACKUP=()
declare -a REC_ORDER=()
REC_EMPTY="-"

record_load() {
    REC_KIND=(); REC_STATE=(); REC_BACKUP=(); REC_ORDER=()
    [[ ! -L $STATE ]] || die "$STATE must not be a symlink; replace it with a real folder and run install.sh again."
    [[ -e $RECORD || -L $RECORD ]] || return 0
    [[ ! -L $RECORD ]] || die "$RECORD must not be a symlink; remove it and run install.sh again."
    [[ -f $RECORD ]] || die "$RECORD is not a file; move it aside and run install.sh again."
    local kind path state backup
    while IFS=$'\t' read -r kind path state backup || [[ -n ${kind-} ]]; do
        [[ -n $kind && -n $path ]] || continue
        if [[ $state == "$REC_EMPTY" ]]; then state=""; fi
        if [[ $backup == "$REC_EMPTY" ]]; then backup=""; fi
        if [[ -n $backup && $backup != "$path.before-uling-dots" ]]; then
            die "Invalid install record $RECORD (unexpected backup path for $path)."
        fi
        REC_ORDER+=("$path")
        REC_KIND["$path"]=$kind
        REC_STATE["$path"]=$state
        REC_BACKUP["$path"]=$backup
    done < "$RECORD"
}

record_set() { # path kind state backup
    local path=$1 kind=$2 state=${3-} backup=${4-}
    if [[ -z ${REC_KIND[$path]+x} ]]; then
        REC_ORDER+=("$path")
    fi
    REC_KIND["$path"]=$kind
    REC_STATE["$path"]=$state
    REC_BACKUP["$path"]=$backup
}

record_del() {
    local path=$1 kept=() p
    unset "REC_KIND[$path]" "REC_STATE[$path]" "REC_BACKUP[$path]"
    for p in "${REC_ORDER[@]}"; do
        [[ $p == "$path" ]] || kept+=("$p")
    done
    REC_ORDER=("${kept[@]}")
}

record_save() {
    local tmp path state backup
    tmp=$(mktemp -- "$STATE/.installed.XXXXXX") || die "Cannot write to $STATE."
    for path in "${REC_ORDER[@]}"; do
        [[ -n ${REC_KIND[$path]+x} ]] || continue
        state=${REC_STATE[$path]-}
        backup=${REC_BACKUP[$path]-}
        [[ -n $state ]] || state=$REC_EMPTY
        [[ -n $backup ]] || backup=$REC_EMPTY
        printf '%s\t%s\t%s\t%s\n' "${REC_KIND[$path]}" "$path" "$state" "$backup" >> "$tmp"
    done
    mv -f -- "$tmp" "$RECORD"
}

init_state_record() {
    local d=$STATE missing=()
    while [[ ! -e $d && ! -L $d ]]; do
        missing+=("$d")
        d=$(dirname -- "$d")
    done
    if [[ ! -d $STATE ]]; then
        mkdir -p -- "$STATE" || die "Cannot create $STATE."
        local i
        for ((i=${#missing[@]}-1; i>=0; i--)); do
            record_set "${missing[i]}" created-dir "" ""
        done
        record_save
    fi
}

ensure_dir() {
    local target=$1 d=$1 missing=() i
    while [[ ! -e $d && ! -L $d ]]; do
        missing+=("$d")
        d=$(dirname -- "$d")
    done
    if [[ ! -d $d ]]; then
        die "Cannot create $target: $d is not a directory."
    fi
    if ((${#missing[@]})); then
        mkdir -p -- "$target" || die "Cannot create $target."
        for ((i=${#missing[@]}-1; i>=0; i--)); do
            record_set "${missing[i]}" created-dir "" ""
        done
        record_save
    fi
}

# --- hashing and comparisons --------------------------------------------------------------

hash_file() { sha256sum -- "$1" | cut -d' ' -f1; }

hash_dir() {
    local dir=$1 entry
    (
        cd -- "$dir" || exit 1
        while IFS= read -r -d '' entry; do
            if [[ -L $entry ]]; then
                printf 'L %s -> %s\n' "$entry" "$(readlink -- "$entry")"
            elif [[ -d $entry ]]; then
                printf 'D %s\n' "$entry"
            elif [[ -f $entry ]]; then
                printf 'F %s %s\n' "$entry" "$(sha256sum -- "$entry" | cut -d' ' -f1)"
            else
                printf 'O %s\n' "$entry"
            fi
        done < <(find . -mindepth 1 -print0 | LC_ALL=C sort -z)
    ) | sha256sum | cut -d' ' -f1
}

text_hash() { printf '%s\n' "$1" | sha256sum | cut -d' ' -f1; }

fonts_desired_hash() {
    {
        printf 'F ./SpaceGrotesk-Regular.otf %s\n' "$(hash_file "$INSTALL/shell/assets/fonts/space-grotesk/SpaceGrotesk-Regular.otf")"
        printf 'F ./SpaceMono-Regular.otf %s\n' "$(hash_file "$INSTALL/shell/assets/fonts/space-mono/SpaceMono-Regular.otf")"
        printf 'F ./UlingDots-Bold.otf %s\n' "$(hash_file "$INSTALL/shell/assets/fonts/uling-dots/UlingDots-Bold.otf")"
        printf 'F ./UlingDots-Regular.otf %s\n' "$(hash_file "$INSTALL/shell/assets/fonts/uling-dots/UlingDots-Regular.otf")"
    } | LC_ALL=C sort | sha256sum | cut -d' ' -f1
}

item_matches() { # kind path state
    local kind=$1 path=$2 state=$3 cur
    case $kind in
        link) [[ -L $path ]] && [[ $(readlink -- "$path" 2>/dev/null || true) == "$state" ]] ;;
        file)
            [[ -f $path && ! -L $path ]] || return 1
            cur=$(hash_file "$path" 2>/dev/null) || return 1
            [[ $cur == "$state" ]] ;;
        dir)
            [[ -d $path && ! -L $path ]] || return 1
            cur=$(hash_dir "$path" 2>/dev/null) || return 1
            [[ $cur == "$state" ]] ;;
        *) return 1 ;;
    esac
}

# --- preflight (no changes) ---------------------------------------------------------------

declare -A PLAN=() PLAN_BACKUP=()
HOOK_CONTENT=""
HOOK_HASH=""
HOOK_ACTION=skip

render_hook() {
    local template user dir user_esc dir_esc
    [[ -f $INSTALL/hypr/pacman/hyprbars.hook ]] || die "Missing $INSTALL/hypr/pacman/hyprbars.hook; is this a complete UlingDots clone?"
    user=$(id -un)
    dir=$INSTALL
    template=$(<"$INSTALL/hypr/pacman/hyprbars.hook")
    user_esc=${user//\\/\\\\}; user_esc=${user_esc//&/\\&}; user_esc=${user_esc//|/\\|}
    dir_esc=${dir//\\/\\\\}; dir_esc=${dir_esc//&/\\&}; dir_esc=${dir_esc//|/\\|}
    HOOK_CONTENT=$(printf '%s\n' "$template" | sed \
        -e '/^# Template:/d' \
        -e "/^[[:space:]]*#/!s|@USER@|$user_esc|g" \
        -e "/^[[:space:]]*#/!s|@DIR@|$dir_esc|g")
    HOOK_HASH=$(printf '%s\n' "$HOOK_CONTENT" | sha256sum | cut -d' ' -f1)
}

plan_destination() { # path kind desired
    local path=$1 kind=$2 desired=$3 backup
    if [[ ! -e $path && ! -L $path ]]; then
        PLAN[$path]=create
        return 0
    fi
    if [[ -n ${REC_KIND[$path]+x} ]]; then
        if [[ ${REC_KIND[$path]} != pending ]] && item_matches "$kind" "$path" "${REC_STATE[$path]}"; then
            if [[ $desired == "${REC_STATE[$path]}" ]]; then
                PLAN[$path]=skip
            else
                PLAN[$path]=update
            fi
            return 0
        fi
        backup=${REC_BACKUP[$path]:-$path.before-uling-dots}
    else
        backup="$path.before-uling-dots"
    fi
    if [[ -e $backup || -L $backup ]]; then
        die "Cannot back up $path: $backup already exists. Move one of them aside and run install.sh again."
    fi
    PLAN[$path]=replace
    PLAN_BACKUP[$path]=$backup
}

plan_first_file() { # path
    if [[ ! -e $1 && ! -L $1 ]]; then
        PLAN[$1]=create
    else
        PLAN[$1]=leave
    fi
}

plan_hook() {
    if [[ -e $HOOK_PATH || -L $HOOK_PATH ]]; then
        local current=""
        if [[ -f $HOOK_PATH && ! -L $HOOK_PATH ]]; then
            current=$(sha256sum -- "$HOOK_PATH" 2>/dev/null | cut -d' ' -f1 || true)
        fi
        if [[ -n $current && $current == "$HOOK_HASH" ]]; then
            HOOK_ACTION=skip
            return 0
        fi
        if [[ -n $current && -n ${REC_KIND[$HOOK_PATH]+x} && ${REC_KIND[$HOOK_PATH]} == file && ${REC_STATE[$HOOK_PATH]} == "$current" ]]; then
            HOOK_ACTION=update
            return 0
        fi
        if [[ -e $HOOK_BACKUP || -L $HOOK_BACKUP ]]; then
            die "Cannot back up $HOOK_PATH: $HOOK_BACKUP already exists. Move one of them aside and run install.sh again."
        fi
        HOOK_ACTION=replace
    else
        HOOK_ACTION=install
    fi
}

check_sources() {
    local f
    for f in \
        "$INSTALL/shell/assets/fonts/uling-dots/UlingDots-Regular.otf" \
        "$INSTALL/shell/assets/fonts/uling-dots/UlingDots-Bold.otf" \
        "$INSTALL/shell/assets/fonts/space-grotesk/SpaceGrotesk-Regular.otf" \
        "$INSTALL/shell/assets/fonts/space-mono/SpaceMono-Regular.otf" \
        "$INSTALL/shell/assets/icons/uling-dots-settings.svg" \
        "$INSTALL/shell/assets/wallpaper/uling-dots.png" \
        "$INSTALL/shell/qs/run.sh" \
        "$INSTALL/scripts/desktop-settings.py" \
        "$INSTALL/hypr/scripts/build-plugins" \
        "$INSTALL/hypr/dolphin/uling-dots-wallpaper.desktop" \
        "$INSTALL/system/quickshell/build" \
        "$INSTALL/hypr/pacman/hyprbars.hook"; do
        [[ -f $f ]] || die "Missing $f; is this a complete UlingDots clone?"
    done
    command -v python3 >/dev/null 2>&1 || die "python3 is required; install the required packages and run install.sh again."
}

preflight_destinations() {
    plan_destination "$HYPR_LINK" link "$HYPR_TARGET"
    plan_destination "$UWSM_LINK" link "$UWSM_TARGET"
    plan_destination "$FONTS_DIR" dir "$(fonts_desired_hash)"
    plan_destination "$DESKTOP_ENTRY" file "$(text_hash "$(desktop_entry_content)")"
    if has_dolphin; then
        plan_destination "$SERVICE_MENU" link "$SERVICE_MENU_TARGET"
    fi
    plan_first_file "$CONFIG_SETTINGS"
    plan_first_file "$CONFIG_HYPR_SETTINGS"
    plan_first_file "$WALLPAPER_JSON"
    plan_first_file "$WALLPAPER_LINK"
    if (( ! NO_PACKAGES )); then
        plan_hook
    fi
}

# --- generated contents -------------------------------------------------------------------

desktop_entry_content() {
    printf '%s\n' \
        "[Desktop Entry]" \
        "Type=Application" \
        "Name=Settings" \
        "Comment=UlingDots desktop settings" \
        "Exec=qs -p $INSTALL/shell/qs ipc call settings open" \
        "Icon=$INSTALL/shell/assets/icons/uling-dots-settings.svg" \
        "Categories=Settings;"
}

wallpaper_content() {
    python3 -B -c 'import json, sys; print(json.dumps({"image": sys.argv[1], "screens": {}}, indent=2))' "$WALLPAPER_IMAGE"
}

detect_kb_layout() {
    LAYOUT=""
    VARIANT=""
    if command -v localectl >/dev/null 2>&1; then
        local out
        out=$(localectl status 2>/dev/null || true)
        LAYOUT=$(printf '%s\n' "$out" | sed -n 's/^[[:space:]]*X11 Layout:[[:space:]]*//p' | head -n 1)
        VARIANT=$(printf '%s\n' "$out" | sed -n 's/^[[:space:]]*X11 Variant:[[:space:]]*//p' | head -n 1)
        if [[ -z $LAYOUT ]]; then
            LAYOUT=$(printf '%s\n' "$out" | sed -n 's/^[[:space:]]*VC Keymap:[[:space:]]*//p' | head -n 1)
        fi
    fi
    if [[ $LAYOUT == "(unset)" ]]; then LAYOUT=""; fi
    if [[ $VARIANT == "(unset)" ]]; then VARIANT=""; fi
}

render_first_files() { # directory
    local outdir=$1
    python3 -B - "$INSTALL/scripts/desktop-settings.py" "$LAYOUT" "$VARIANT" "$outdir/settings.json" "$outdir/hypr-settings.lua" <<'PY'
import importlib.util
import json
import sys

helper, layout, variant, settings_path, lua_path = sys.argv[1:6]
spec = importlib.util.spec_from_file_location("desktop_settings", helper)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

layouts = None
raw = layout.strip()
if raw and raw != "(unset)":
    names = [name.strip() for name in raw.split(",")]
    variants = [value.strip() for value in variant.split(",")] if variant.strip() else []
    pairs = [{"layout": name, "variant": variants[i] if i < len(variants) else ""}
             for i, name in enumerate(names)]
    try:
        mod.render_layouts(pairs)
        layouts = pairs
    except ValueError:
        layouts = None
if not layouts:
    layouts = [{"layout": "us", "variant": ""}]

body = mod.render_sections({"input": mod.render_input({"kbLayouts": layouts})})
doc = {"version": 1, "input": {"overrides": {"kbLayouts": layouts}}}
with open(settings_path, "w", encoding="utf-8") as f:
    f.write(json.dumps(doc, indent=2) + "\n")
with open(lua_path, "wb") as f:
    f.write(body)
PY
}

# --- install steps ------------------------------------------------------------------------

TMP_PATHS=()
cleanup() {
    local p
    for p in "${TMP_PATHS[@]}"; do
        if [[ -e $p || -L $p ]]; then
            rm -rf -- "$p"
        fi
    done
}
trap cleanup EXIT

sync_link() { # path target
    local path=$1 target=$2 backup=""
    local action=${PLAN[$path]:-leave}
    case $action in
        skip) say "Already installed: $path"; return 0 ;;
        leave) return 0 ;;
    esac
    ensure_dir "$(dirname -- "$path")"
    if [[ -n ${REC_BACKUP[$path]+x} ]]; then
        backup=${REC_BACKUP[$path]}
    fi
    if [[ $action == update ]]; then
        rm -f -- "$path"
        record_set "$path" link "$target" "$backup"
        record_save
        ln -s -- "$target" "$path"
        say "Updated $path -> $target"
        return 0
    fi
    if [[ $action == replace ]]; then
        backup=${PLAN_BACKUP[$path]}
        record_set "$path" pending "" "$backup"
        record_save
        mv -- "$path" "$backup"
        say "Backed up $path to $backup"
    fi
    record_set "$path" link "$target" "$backup"
    record_save
    ln -s -- "$target" "$path"
    say "Linked $path -> $target"
}

sync_file_content() { # path mode content record
    local path=$1 mode=$2 content=$3 record=${4:-1} backup="" tmp hash
    local action=${PLAN[$path]:-leave}
    case $action in
        skip|leave) return 0 ;;
    esac
    ensure_dir "$(dirname -- "$path")"
    if [[ -n ${REC_BACKUP[$path]+x} ]]; then
        backup=${REC_BACKUP[$path]}
    fi
    if [[ $action == replace ]]; then
        backup=${PLAN_BACKUP[$path]}
        record_set "$path" pending "" "$backup"
        record_save
        mv -- "$path" "$backup"
        say "Backed up $path to $backup"
    fi
    tmp=$(mktemp -- "$path.XXXXXX") || die "Cannot write to $(dirname -- "$path")."
    TMP_PATHS+=("$tmp")
    printf '%s\n' "$content" > "$tmp"
    chmod "$mode" -- "$tmp"
    hash=$(hash_file "$tmp")
    if [[ $action == update ]]; then
        mv -f -- "$tmp" "$path"
        if ((record)); then
            record_set "$path" file "$hash" "$backup"
            record_save
        fi
        say "Updated $path"
        return 0
    fi
    if ((record)); then
        record_set "$path" file "$hash" "$backup"
        record_save
    fi
    mv -f -- "$tmp" "$path"
    say "Wrote $path"
}

sync_fonts() {
    local path=$FONTS_DIR backup="" tmp hash parent
    local action=${PLAN[$path]:-leave}
    case $action in
        skip) say "Fonts already installed: $path"; return 0 ;;
        leave) return 0 ;;
    esac
    parent=$(dirname -- "$path")
    ensure_dir "$parent"
    if [[ -n ${REC_BACKUP[$path]+x} ]]; then
        backup=${REC_BACKUP[$path]}
    fi
    if [[ $action == replace ]]; then
        backup=${PLAN_BACKUP[$path]}
        record_set "$path" pending "" "$backup"
        record_save
        mv -- "$path" "$backup"
        say "Backed up $path to $backup"
    fi
    tmp=$(mktemp -d -- "$parent/.uling-dots-fonts.XXXXXX") || die "Cannot write to $parent."
    TMP_PATHS+=("$tmp")
    install -m 644 -- "$INSTALL/shell/assets/fonts/uling-dots/UlingDots-Regular.otf" "$tmp/"
    install -m 644 -- "$INSTALL/shell/assets/fonts/uling-dots/UlingDots-Bold.otf" "$tmp/"
    install -m 644 -- "$INSTALL/shell/assets/fonts/space-grotesk/SpaceGrotesk-Regular.otf" "$tmp/"
    install -m 644 -- "$INSTALL/shell/assets/fonts/space-mono/SpaceMono-Regular.otf" "$tmp/"
    hash=$(hash_dir "$tmp")
    if [[ $action == update ]]; then
        rm -rf -- "$path"
        mv -- "$tmp" "$path"
        record_set "$path" dir "$hash" "$backup"
        record_save
        say "Updated fonts in $path"
        return 0
    fi
    record_set "$path" dir "$hash" "$backup"
    record_save
    mv -- "$tmp" "$path"
    say "Copied fonts to $path"
}

install_first_config_files() {
    local need=0 path gen settings lua
    for path in "$CONFIG_SETTINGS" "$CONFIG_HYPR_SETTINGS"; do
        if [[ ${PLAN[$path]:-leave} == create ]]; then need=1; fi
    done
    ((need)) || return 0
    gen=$(mktemp -d) || die "Cannot create a temporary directory."
    TMP_PATHS+=("$gen")
    detect_kb_layout
    render_first_files "$gen"
    settings=$(<"$gen/settings.json")
    lua=$(<"$gen/hypr-settings.lua")
    sync_file_content "$CONFIG_SETTINGS" 600 "$settings" 0
    sync_file_content "$CONFIG_HYPR_SETTINGS" 600 "$lua" 0
}

install_wallpaper_state() {
    if [[ ${PLAN[$WALLPAPER_JSON]:-leave} == create ]]; then
        sync_file_content "$WALLPAPER_JSON" 644 "$(wallpaper_content)" 1
    fi
    sync_link "$WALLPAPER_LINK" "$WALLPAPER_IMAGE"
}

build_plugins() {
    ensure_dir "$LIB_DIR"
    if bash "$INSTALL/hypr/scripts/build-plugins"; then
        say "Plugins built."
    else
        warn "Plugin build failed; title bars and X11 title-bar dragging are unavailable until it succeeds. Run $INSTALL/hypr/scripts/build-plugins again after fixing it, or install the pacman hook to rebuild them after Hyprland updates."
    fi
}

# Quickshell 0.3.2 can crash at start; system/quickshell/build installs it with a fix.
build_quickshell() {
    local -a opts=()
    bash "$INSTALL/system/quickshell/build" --needed || return 0
    if (( NO_PACKAGES )); then
        say "Quickshell 0.3.2 can crash at start. For a build with a fix, run: $INSTALL/system/quickshell/build"
        return 0
    fi
    if ! ask "Quickshell 0.3.2 can crash at start. Build it with a fix? (takes a few minutes, uses sudo)" y; then
        say "Kept Quickshell as it is. To build it later, run: $INSTALL/system/quickshell/build"
        return 0
    fi
    (( YES )) && opts+=(--yes)
    bash "$INSTALL/system/quickshell/build" "${opts[@]}" \
        || warn "The Quickshell build failed; the version you have stays. To try again, run: $INSTALL/system/quickshell/build"
}

install_hook() {
    local tmp prev_backup backup="" hash
    if (( NO_PACKAGES )); then
        say "Skipped the pacman hook (--no-packages never uses sudo)."
        return 0
    fi
    if [[ ${HOOK_ACTION:-skip} == skip ]]; then
        say "Pacman hook already up to date: $HOOK_PATH"
        return 0
    fi
    if [[ $HOOK_ACTION != update ]] && ! ask "Install the pacman hook that rebuilds the plugins after Hyprland updates? (uses sudo)" y; then
        say "Skipped the pacman hook."
        return 0
    fi
    command -v sudo >/dev/null 2>&1 || { warn "sudo is not available; skipped the pacman hook."; return 0; }
    prev_backup=${REC_BACKUP[$HOOK_PATH]-}
    if [[ $HOOK_ACTION == update ]]; then
        backup=$prev_backup
        tmp=$(mktemp -- "$STATE/.hook.XXXXXX") || die "Cannot write to $STATE."
        TMP_PATHS+=("$tmp")
        printf '%s\n' "$HOOK_CONTENT" > "$tmp"
        chmod 644 -- "$tmp"
        hash=$(hash_file "$tmp")
        if sudo install -m 644 -D -- "$tmp" "$HOOK_PATH"; then
            record_set "$HOOK_PATH" file "$hash" "$backup"
            record_save
            say "Updated pacman hook: $HOOK_PATH"
        else
            warn "Could not update $HOOK_PATH with sudo; the hook was not changed."
        fi
        return 0
    fi
    if [[ $HOOK_ACTION == replace ]]; then
        backup=$HOOK_BACKUP
        record_set "$HOOK_PATH" pending "" "$backup"
        record_save
        if ! sudo mv -- "$HOOK_PATH" "$backup"; then
            warn "Could not back up $HOOK_PATH with sudo; skipped the pacman hook."
            record_del "$HOOK_PATH"
            record_save
            return 0
        fi
        say "Backed up $HOOK_PATH to $backup"
    else
        backup=$prev_backup
    fi
    tmp=$(mktemp -- "$STATE/.hook.XXXXXX") || die "Cannot write to $STATE."
    TMP_PATHS+=("$tmp")
    printf '%s\n' "$HOOK_CONTENT" > "$tmp"
    chmod 644 -- "$tmp"
    hash=$(hash_file "$tmp")
    record_set "$HOOK_PATH" file "$hash" "$backup"
    record_save
    if sudo install -m 644 -D -- "$tmp" "$HOOK_PATH"; then
        say "Installed pacman hook: $HOOK_PATH"
    else
        warn "Could not install $HOOK_PATH with sudo; the hook was not installed."
    fi
}

final_message() {
    say ""
    say "Done. Log out and choose \"Hyprland (uwsm-managed)\" at the login screen."
    say "First steps: Super toggles the launcher, Super+Comma opens Settings, Super+Shift+Return opens a terminal."
    say "Private settings go in ~/.config/uling-dots (settings.json, local.lua, env, calendars.json); examples are in $INSTALL/examples."
}

install_dots() {
    check_root
    check_arch
    check_location
    check_xdg
    install_packages
    check_hyprland_version
    check_sources
    record_load
    render_hook
    preflight_destinations
    init_state_record
    sync_link "$HYPR_LINK" "$HYPR_TARGET"
    sync_link "$UWSM_LINK" "$UWSM_TARGET"
    sync_fonts
    sync_file_content "$DESKTOP_ENTRY" 644 "$(desktop_entry_content)" 1
    install_first_config_files
    install_wallpaper_state
    if has_dolphin; then
        sync_link "$SERVICE_MENU" "$SERVICE_MENU_TARGET"
    fi
    build_plugins
    build_quickshell
    install_hook
    final_message
}

# --- uninstall ----------------------------------------------------------------------------

is_fixed_item_path() {
    case $1 in
        "$HYPR_LINK"|"$UWSM_LINK"|"$FONTS_DIR"|"$DESKTOP_ENTRY"|"$SERVICE_MENU"|"$WALLPAPER_JSON"|"$WALLPAPER_LINK"|"$HOOK_PATH") return 0 ;;
    esac
    return 1
}

clean_plugin_artifacts() {
    local f cache
    if [[ -d $LIB_DIR && ! -L $LIB_DIR ]]; then
        for f in "$LIB_DIR"/hyprbars-*.so "$LIB_DIR"/x11-titlebar-drag-*.so; do
            if [[ -e $f || -L $f ]]; then
                rm -f -- "$f"
                say "Removed plugin: $f"
            fi
        done
    fi
    if [[ -d $CACHE_DIR && ! -L $CACHE_DIR ]]; then
        for cache in "$CACHE_DIR/hyprbars" "$CACHE_DIR/x11-titlebar-drag" "$CACHE_DIR/quickshell"; do
            if [[ -e $cache || -L $cache ]]; then
                rm -rf -- "$cache"
                say "Removed build cache: $cache"
            fi
        done
        rmdir -- "$CACHE_DIR" 2>/dev/null || true
    fi
}

is_allowed_created_dir() {
    local d=$1 p
    [[ -n $d && $d != "$HOME" && $d == "$HOME"/* && $d != *..* ]] || return 1
    for p in "$HYPR_LINK" "$UWSM_LINK" "$FONTS_DIR" "$DESKTOP_ENTRY" "$SERVICE_MENU" "$WALLPAPER_JSON" "$WALLPAPER_LINK" "$HOOK_PATH" "$LIB_DIR"; do
        [[ $p == "$d" || $p == "$d"/* ]] && return 0
    done
    return 1
}

uninstall_status() { # kind path state
    local kind=$1 path=$2 state=$3 cur
    if [[ ! -e $path && ! -L $path ]]; then
        printf 'absent\n'
        return 0
    fi
    case $kind in
        link)
            if [[ -L $path ]]; then
                cur=$(readlink -- "$path" 2>/dev/null || true)
                [[ $cur == "$state" ]] && printf 'unchanged\n' || printf 'changed\n'
            else
                printf 'changed\n'
            fi ;;
        file)
            if [[ -f $path && ! -L $path ]]; then
                if cur=$(hash_file "$path" 2>/dev/null); then
                    [[ $cur == "$state" ]] && printf 'unchanged\n' || printf 'changed\n'
                else
                    printf 'changed\n'
                fi
            else
                printf 'changed\n'
            fi ;;
        dir)
            if [[ -d $path && ! -L $path ]]; then
                if cur=$(hash_dir "$path" 2>/dev/null); then
                    [[ $cur == "$state" ]] && printf 'unchanged\n' || printf 'changed\n'
                else
                    printf 'changed\n'
                fi
            else
                printf 'changed\n'
            fi ;;
        *) printf 'changed\n' ;;
    esac
}

HOOK_ASKED=0
HOOK_ALLOWED=0

allow_hook_sudo() {
    if ((HOOK_ASKED)); then
        ((HOOK_ALLOWED))
        return
    fi
    HOOK_ASKED=1
    if ask "Use sudo to remove or restore $HOOK_PATH?" y; then
        HOOK_ALLOWED=1
        return 0
    fi
    HOOK_ALLOWED=0
    return 1
}

uninstall_remove() { # path kind
    local path=$1 kind=$2
    if [[ $path == "$HOOK_PATH" ]]; then
        allow_hook_sudo || return 1
        sudo rm -f -- "$path"
    elif [[ $kind == dir ]]; then
        rm -rf -- "$path"
    else
        rm -f -- "$path"
    fi
}

uninstall_move_back() { # path backup
    local path=$1 backup=$2
    if [[ $path == "$HOOK_PATH" ]]; then
        allow_hook_sudo || return 1
        sudo mv -- "$backup" "$path"
    else
        mv -- "$backup" "$path"
    fi
}

uninstall_item() { # path kind state backup
    local path=$1 kind=$2 state=$3 backup=$4 status
    if ! is_fixed_item_path "$path"; then
        record_del "$path"; record_save
        return 0
    fi
    if [[ $path == "$HOOK_PATH" && -n $backup && $backup != "$HOOK_BACKUP" ]]; then
        warn "Ignoring invalid backup for $path in $RECORD."
        record_del "$path"; record_save
        return 0
    fi
    status=$(uninstall_status "$kind" "$path" "$state")
    if [[ $path == "$HOOK_PATH" && $NO_PACKAGES -eq 1 ]]; then
        if [[ $status == changed ]]; then
            say "Kept $HOOK_PATH (changed since install; --no-packages never uses sudo). Remove it with: sudo rm -f $HOOK_PATH"
            if [[ -n $backup && ( -e $backup || -L $backup ) ]]; then
                say "Its backup stays at $backup."
            fi
        elif [[ -n $backup && ( -e $backup || -L $backup ) ]]; then
            if [[ $status == absent ]]; then
                say "Kept hook backup $backup (--no-packages never uses sudo). Restore it with: sudo mv $backup $HOOK_PATH"
            else
                say "Kept $HOOK_PATH (--no-packages never uses sudo). Restore the previous hook with: sudo rm -f $HOOK_PATH && sudo mv $backup $HOOK_PATH"
            fi
        else
            say "Kept $HOOK_PATH (--no-packages never uses sudo). Remove it with: sudo rm -f $HOOK_PATH"
        fi
        return 0
    fi
    case $status in
        absent)
            if [[ -n $backup && ( -e $backup || -L $backup ) ]]; then
                if ! uninstall_move_back "$path" "$backup"; then
                    say "Kept $path (sudo was declined or failed); run install.sh --uninstall again."
                    return 0
                fi
                say "Restored $path from $backup"
            fi ;;
        unchanged)
            if ! uninstall_remove "$path" "$kind"; then
                say "Kept $path (sudo was declined or failed); run install.sh --uninstall again."
                return 0
            fi
            if [[ -n $backup && ( -e $backup || -L $backup ) ]]; then
                if ! uninstall_move_back "$path" "$backup"; then
                    say "Removed $path, but could not restore $backup; run install.sh --uninstall again."
                    return 0
                fi
                say "Restored $path from $backup"
            else
                say "Removed $path"
            fi ;;
        changed)
            if [[ -n $backup && ( -e $backup || -L $backup ) ]]; then
                say "Kept $path (changed since install); backup $backup stays beside it."
            else
                say "Kept $path (changed since install)."
            fi ;;
    esac
    record_del "$path"
    record_save
}

uninstall_dots() {
    check_root
    record_load
    clean_plugin_artifacts
    if [[ ! -f $RECORD ]] || ((${#REC_ORDER[@]} == 0)); then
        if [[ -f $RECORD ]]; then rm -f -- "$RECORD"; fi
        say "Nothing to uninstall: no UlingDots install record found."
        return 0
    fi
    local -a order=("${REC_ORDER[@]}") created=()
    local path kind state backup d remaining=0
    for path in "${order[@]}"; do
        kind=${REC_KIND[$path]-}
        state=${REC_STATE[$path]-}
        backup=${REC_BACKUP[$path]-}
        if [[ $kind == created-dir ]]; then
            if is_allowed_created_dir "$path"; then created+=("$path"); fi
            continue
        fi
        uninstall_item "$path" "$kind" "$state" "$backup"
    done
    for path in "${REC_ORDER[@]}"; do
        [[ ${REC_KIND[$path]-} == created-dir ]] || remaining=1
    done
    if ((remaining == 0)); then
        rm -f -- "$RECORD"
        if ((${#created[@]})); then
            while IFS= read -r d; do
                if [[ -n $d && -d $d && ! -L $d ]]; then
                    rmdir -- "$d" 2>/dev/null || true
                fi
            done < <(printf '%s\n' "${created[@]}" | awk '{ print length($0) "\t" $0 }' | sort -rn | cut -f2-)
        fi
    else
        say "Some items were kept; run install.sh --uninstall again after handling them."
    fi
    return 0
}

if ((UNINSTALL)); then
    uninstall_dots
else
    install_dots
fi
