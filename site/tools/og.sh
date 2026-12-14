#!/bin/bash
# Renders the link preview image, site/src/assets/og.png (1200 × 630): the hero as the built page draws it in
# a 1440 px window at the end of its opening, with the header, the lede, the buttons and the version line
# hidden. They are made invisible rather than taken out, because the stage is laid out beside them and does
# not draw without its full height. It needs site/dist and Google Chrome, which draws the 3D with SwiftShader
# when it runs headless.
#
#   python3 site/build.py && site/tools/og.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
dist="$here/../dist"
[[ -f "$dist/index.html" ]] || { echo "og.sh: run python3 site/build.py first" >&2; exit 1; }
page="$dist/og-render.html"
profile=$(mktemp -d)
trap 'rm -rf "$page" "$profile"' EXIT
python3 - "$dist/index.html" "$page" <<'PY'
import pathlib, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
hide = "<style>.site-header, .hero-lede, .cta, .hero-meta { visibility: hidden !important; }</style>"
assert text.count("</head>") == 1
pathlib.Path(sys.argv[2]).write_text(text.replace("</head>", hide + "\n</head>"), encoding="utf-8")
PY
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --hide-scrollbars \
  --force-device-scale-factor=0.8333333 --window-size=1440,756 --enable-unsafe-swiftshader --use-angle=swiftshader \
  --virtual-time-budget=12000 --user-data-dir="$profile" \
  --screenshot="$here/../src/assets/og.png" "file://$page" >/dev/null 2>&1
sips -g pixelWidth -g pixelHeight "$here/../src/assets/og.png" | tail -2
