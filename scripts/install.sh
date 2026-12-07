#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
app="$HOME/Applications/mdview.app"
bin_dir="$HOME/.local/bin"
link="$bin_dir/mdview"

if [ -e "$link" ] || [ -L "$link" ]; then
    [ "$(readlink "$link" || true)" = "$app/Contents/MacOS/mdview" ] || {
        echo "Refusing to overwrite $link." >&2
        exit 1
    }
fi
if [ -e "$app" ] || [ -L "$app" ]; then
    echo "$app already exists. Quit and move it aside before updating." >&2
    exit 1
fi

./scripts/bundle.sh
mkdir -p "$HOME/Applications" "$bin_dir"
ditto .build/mdview.app "$app"
if [ ! -L "$link" ]; then ln -s "$app/Contents/MacOS/mdview" "$link"; fi
printf 'Installed %s\n' "$link"
