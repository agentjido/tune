#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
build=tmp/workbench-css
mkdir -p "$build" priv

if [ ! -x "$build/node_modules/.bin/tailwindcss" ]; then
  npm install --prefix "$build" --no-audit --no-fund --ignore-scripts --no-save \
    tailwindcss@4.3.5 @tailwindcss/cli@4.3.5 daisyui@5.8.1
fi

cat > "$build/tune.css" <<'CSS'
@import "tailwindcss" source(none);
@source "../../lib/tune/ui";
@plugin "daisyui" {
  themes: dark --default;
  logs: false;
}
CSS

"$build/node_modules/.bin/tailwindcss" -i "$build/tune.css" -o priv/tune.css --minify
