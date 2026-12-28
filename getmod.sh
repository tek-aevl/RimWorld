#!/usr/bin/env bash
# Pick mods from tek-aevl/RimWorld and install them into your RimWorld Mods folder.
# Usage: bash getmod.sh
# Other location: MODS=/path/to/RimWorld/Mods bash getmod.sh
set -euo pipefail
shopt -s nullglob

# Find RimWorld: native, Flatpak and Snap Steam (plus extra library drives) and GOG
find_mods() {
    local label root lib
    local -A seen=()
    while IFS='|' read -r label root; do
        [ -d "$root/steamapps" ] || continue
        while read -r lib; do
            add "$label" "$lib/steamapps/common/RimWorld/Mods"
        done < <(echo "$root"; sed -nE 's/^[[:space:]]*"path"[[:space:]]+"(.*)"/\1/p' "$root/steamapps/libraryfolders.vdf" 2>/dev/null)
    done <<LIST
Steam|$HOME/.local/share/Steam
Steam|$HOME/.steam/steam
Steam|$HOME/.steam/debian-installation
Flatpak Steam|$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam
Snap Steam|$HOME/snap/steam/common/.local/share/Steam
LIST
    add "GOG" "$HOME/GOG Games/RimWorld/game/Mods"
}
add() {
    [ -d "$2" ] || return 0
    local real
    real=$(realpath "$2")
    [ -z "${seen[$real]:-}" ] || return 0
    seen[$real]=1
    found+=("$real")
    labels+=("$1")
}

choose_mods() {
    found=() labels=()
    find_mods
    if [ "${#found[@]}" -gt 0 ]; then
        echo "Found RimWorld:"
        for i in "${!found[@]}"; do
            echo "  $((i+1))) ${labels[i]}: ${found[i]}"
        done
    else
        echo "Could not find RimWorld automatically."
    fi
    read -rp "Enter a number, or type the path to your Mods folder: " answer
    if [[ "$answer" =~ ^[1-9][0-9]*$ ]] && (( answer <= ${#found[@]} )); then
        mods="${found[answer-1]}"
    else
        mods="${answer/#\~/$HOME}"
    fi
}

mods="${MODS:-}"
[ -n "$mods" ] || choose_mods
url="https://github.com/tek-aevl/RimWorld/archive/refs/heads/main.tar.gz"
[ -d "$mods" ] || { echo "Mods folder not found: $mods"; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL "$url" -o "$tmp/repo.tar.gz"
tar -xzf "$tmp/repo.tar.gz" -C "$tmp" --strip-components=1

# Text of the first <tag> in About.xml, on one line, ignoring dependency entries
about() {
    tr '\r\n\t' '   ' < "$2" |
        sed -E 's/<modDependencies.*<\/modDependencies>//' |
        { grep -oP "<$1>\s*\K[^<]*" || true; } | head -n1 |
        sed -E 's/\\n/ /g; s/ +/ /g; s/&lt;[^&]*&gt;//g; s/&amp;/\&/g'
}

names=() hints=() picked=()
for dir in "$tmp"/Mods/*/; do
    dir="${dir%/}"
    xml="$dir/About/About.xml"
    title="" hint=""
    if [ -f "$xml" ]; then
        title=$(about name "$xml")
        hint=$(about description "$xml")
    fi
    [ "${#hint}" -le 100 ] || hint="${hint:0:97}..."
    names+=("${dir##*/}")
    hints+=("${title:-${dir##*/}}: ${hint:-no description}")
    picked+=(" ")
done
[ "${#names[@]}" -gt 0 ] || { echo "No mods found in the repo"; exit 1; }

while true; do
    echo
    for i in "${!names[@]}"; do
        mark=""
        [ -e "$mods/${names[i]}" ] && mark=" (installed)"
        printf '%2d [%s] %s%s\n      %s\n' $((i+1)) "${picked[i]}" "${names[i]}" "$mark" "${hints[i]}"
    done
    read -rp "Number to check/uncheck, a=all, i=install, q=quit: " choice
    case "$choice" in
        q) exit 0 ;;
        i) break ;;
        a) for i in "${!names[@]}"; do picked[i]="x"; done ;;
        *)
            if [[ "$choice" =~ ^[1-9][0-9]*$ ]] && (( choice <= ${#names[@]} )); then
                i=$((choice-1))
                if [ "${picked[i]}" = "x" ]; then picked[i]=" "; else picked[i]="x"; fi
            fi ;;
    esac
done

for i in "${!names[@]}"; do
    [ "${picked[i]}" = "x" ] || continue
    name="${names[i]}"
    # Keep the old copy outside Mods so the game doesn't load it twice
    if [ -L "$mods/$name" ]; then
        rm "$mods/$name"
    elif [ -e "$mods/$name" ]; then
        backup="$HOME/rimworld-mod-backups/$name-$(date +%Y%m%d-%H%M%S)"
        mkdir -p "$(dirname "$backup")"
        mv "$mods/$name" "$backup"
        echo "Old copy moved to $backup"
    fi
    mv "$tmp/Mods/$name" "$mods/$name"
    echo "Installed $name"
done
