#!/bin/zsh
# Builds a game for web browsers: web.sh <the game's Web folder> build | serve | test <pictures folder>
# Each game has a web.sh of its own that calls this one. See README.md.
set -euo pipefail
KIT_WEB="${0:A:h}"
WEB="${1:A}"
GAME="${WEB:h}"
DO="${2:-build}"
source "$WEB/game.sh"
MODULE="${NAME// /}"            # Rocket Raid's modules are RocketRaidApp and RocketRaidCore, and its builds go in Rocket-Raid-Web
ID="${MODULE:l}"
BUILD="${WEB_BUILD_DIR:-$HOME/Developer/Builds/${NAME// /-}-Web}"
SITE="$BUILD/site"

case "$DO" in
serve)
  echo "Open http://localhost:$PORT (Ctrl-C to stop)."
  cd "$SITE"
  exec python3 -m http.server "$PORT" --bind 127.0.0.1 ;;
test)
  exec node "$KIT_WEB/test.mjs" "$SITE" "$WEB/test.mjs" "${3:?Say where to put the pictures}" ;;
build) ;;
*) echo "web.sh does build, serve or test, not $DO" >&2; exit 1 ;;
esac

SWIFT="$HOME/Library/Developer/Toolchains/swift-6.4.4-RELEASE.xctoolchain/usr/bin/swift"
SDK=swift-6.4.4-RELEASE_wasm
TOOLS="${WEB_TOOLS_DIR:-$HOME/Developer/Builds/BBCGameKit/web-tools}"
mkdir -p "$SITE"

# ---- The game's own source, and the BBCGameKit release it uses. The only changes are that imports of Apple's frameworks
# become "import AppleShims", and that one number is written out: Int is 32 bits on the web, where 1 << 53 would be 0.
swift package --package-path "$GAME" --scratch-path "$BUILD/.kit" resolve
KIT="$BUILD/.kit/checkouts/BBCGameKit"
NEW="$BUILD/.new"
rm -rf "$NEW"
mkdir -p "$NEW"/package/Sources/{AppleShims,BBCFrame,BBCController,BBCHighScores,"$MODULE"Core,"$MODULE"Web} "$NEW/exporter/Sources/Exporter"
APPLE='AppKit|AVFoundation|Accelerate|CoreGraphics|CoreHaptics|CoreText|Foundation|GameController|Metal|MetalKit|QuartzCore|os|simd'
# Objective-C selectors, which the web has none of, become closures.
web() { sed -E -e "s/^import ($APPLE)$/import AppleShims/" -e 's/Double\(1 << 53\)/9007199254740992.0/' -e 's/@objc (private )?func/\1func/' \
  -e 's/addObserver\(self, selector: #selector\(([A-Za-z]+)\), name: ([.A-Za-z]+), object: nil\)/addObserver(forName: \2, object: nil, queue: .main) { [weak self] in self?.\1($0) }/' "$1"; }
FROM="$GAME/Sources/${MODULE}App"
TO="$NEW/package/Sources"
APP="$TO/${MODULE}Web"

for m in BBCFrame BBCController BBCHighScores; do web "$KIT/Sources/$m/$m.swift" > "$TO/$m/$m.swift"; done
# How soft and dark the picture behind a title page is; the page does the blurring. Older releases have none.
{ echo 'import AppleShims'; echo 'public enum TitleBackdrop {'
  grep -hE '^    public static let (blur|fade|linearFade): ' "$KIT/Sources/BBCFrame/TitleBackdrop.swift" 2>/dev/null || echo '    public static let blur: Float = 0'
  echo '}'; } > "$TO/BBCFrame/TitleBackdrop.swift"
for f in "$GAME/Sources/${MODULE}Core"/*.swift; do web "$f" > "$TO/${MODULE}Core/${f:t}"; done
for f in GameScene Effects Batch Input Audio; do web "$FROM/$f.swift" > "$APP/$f.swift"; done
# Artwork files the game itself reads something from; the pictures in them are left out, as the atlas has them.
for f in ${USES:-}; do web "$FROM/$f.swift" | sed -E 's/"[A-Za-z0-9+\/=]{200,}"/""/' > "$APP/$f.swift"; done
# The parts of three more files that are not tied to Metal or Core Graphics.
web "$FROM/Renderer.swift" | sed '/^final class Renderer/,$d' > "$APP/FrameData.swift"
web "$FROM/Atlas.swift" | sed -E '/^\/\/\/ (Builds the single|Dual-layer 4096x4096) texture atlas/,$d' > "$APP/AtlasTypes.swift"
{ echo 'import AppleShims'; web "$FROM/Art.swift" | sed -n '/^struct SplitMix/,/^}/p'; } > "$APP/SplitMix.swift"
if grep -rnE '<< *(3[2-9]|[45][0-9]|6[0-3])' "$TO"; then echo "A shift above needs more than 32 bits" >&2; exit 1; fi

cp "$KIT_WEB"/Sources/AppleShims/*.swift "$TO/AppleShims/"
cp "$KIT_WEB"/Sources/Game/*.swift "$WEB/Join.swift" "$APP/"
sed "s/GAME/$MODULE/g" "$KIT_WEB/Package.swift.in" > "$NEW/package/Package.swift"
# Only files that have changed are replaced, so that Swift need not compile the rest again.
rsync -rc --delete "$NEW/package/" "$BUILD/package/"

# ---- Artwork: drawn once on this Mac by the game's own code.
cp "$KIT_WEB/Sources/Exporter/main.swift" "$FROM/Atlas.swift" "$NEW/exporter/Sources/Exporter/"
for f in $ART; do cp "$FROM/$f.swift" "$NEW/exporter/Sources/Exporter/"; done
[[ ! -f "$WEB/Export.swift" ]] || cp "$WEB/Export.swift" "$NEW/exporter/Sources/Exporter/"
PARTS='[.executableTarget(name: "Exporter")]'
if grep -q '^import BBCFrame$' "$NEW"/exporter/Sources/Exporter/*.swift; then     # its lettering is drawn by BBCGameKit
  cp -R "$KIT/Sources/BBCFrame" "$NEW/exporter/Sources/"
  chmod -R u+w "$NEW/exporter/Sources/BBCFrame"
  PARTS='[.target(name: "BBCFrame"), .executableTarget(name: "Exporter", dependencies: ["BBCFrame"])]'
fi
echo "// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: \"Exporter\", platforms: [.macOS(.v14)], targets: $PARTS)" > "$NEW/exporter/Package.swift"
rsync -rc --delete "$NEW/exporter/" "$BUILD/exporter/"
rm -rf "$NEW"
# Without this, a game that keeps pictures in a dictionary would have them in a different order each time.
SWIFT_DETERMINISTIC_HASHING=1 swift run -c release --package-path "$BUILD/exporter" --scratch-path "$BUILD/.exporter" Exporter "$BUILD"
gzip -9 -n -c "$BUILD/atlas.raw" > "$SITE/atlas.bin"
LAYERS=("$SITE/atlas.bin")
if [[ "$(head -1 "$BUILD/atlas.txt")" == *normals ]]; then
  gzip -9 -n -c "$BUILD/normals.raw" > "$SITE/normals.bin"
  LAYERS+=("$SITE/normals.bin")
fi
cp "$BUILD/atlas.txt" "$SITE/atlas.txt"

# ---- The program, made smaller by binaryen.
wasm() { "$SWIFT" build -c release --swift-sdk "$SDK" --package-path "$BUILD/package" --scratch-path "$BUILD/.build" "$@"; }
wasm
cp "$(wasm --show-bin-path)/${MODULE}Web.wasm" "$BUILD/$ID.wasm"
[[ -x "$TOOLS/node_modules/.bin/wasm-opt" ]] || npm install --silent --no-fund --no-audit --prefix "$TOOLS" binaryen
"$TOOLS/node_modules/.bin/wasm-opt" -O3 --enable-bulk-memory --enable-sign-ext --enable-nontrapping-float-to-int --enable-mutable-globals --enable-multivalue --enable-reference-types --strip-debug --strip-producers "$BUILD/$ID.wasm" -o "$BUILD/$ID.opt.wasm"
gzip -9 -n -c "$BUILD/$ID.opt.wasm" > "$SITE/$ID.bin"

# ---- The page. ?v=BUILD becomes a mark made from the contents, so browsers fetch new files after a change and keep old ones.
V=$(cat "$KIT_WEB"/page/* "$WEB/look.js" "${LAYERS[@]}" "$SITE/atlas.txt" "$SITE/$ID.bin" | shasum | cut -c1-10)
for f in "$KIT_WEB"/page/{game,render,speaker}.js "$WEB/look.js"; do sed "s/?v=BUILD/?v=$V/g" "$f" > "$SITE/${f:t}"; done
sed -e "s/?v=BUILD/?v=$V/g" -e "s/GAME_ID/$ID/g" -e "s/GAME/$NAME/g" "$KIT_WEB/page/index.html" > "$SITE/index.html"
cp "$KIT_WEB/page/htaccess" "$SITE/.htaccess"
echo "Build $V"
ls -lA "$SITE"
