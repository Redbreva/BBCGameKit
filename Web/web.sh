#!/bin/zsh
# Builds a game for web browsers: web.sh <the game's Web folder> build | serve | test <pictures folder>
# Each game has a web.sh of its own that calls this one. See README.md.
set -euo pipefail
KIT_WEB="${0:A:h}"
WEB="${1:A}"
GAME="${WEB:h}"
DO="${2:-build}"
source "$WEB/game.sh"
MODULE="${MODULE:-${NAME// /}}"        # Rocket Raid's modules are RocketRaidApp and RocketRaidCore, and its builds go in Rocket-Raid-Web
ID="${${NAME// /}:l}"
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
APPLE='AppKit|AVFoundation|Accelerate|Compression|CoreGraphics|CoreHaptics|CoreText|Foundation|GameController|ImageIO|Metal|MetalKit|QuartzCore|SpriteKit|UniformTypeIdentifiers|Darwin|os|os\.lock|simd'
# Objective-C selectors, which the web has none of, become closures.
web() { sed -E -e "s/^import ($APPLE)$/import AppleShims/" -e 's/Double\(1 << 53\)/9007199254740992.0/' -e 's/@objc (private )?func/\1func/' \
  -e 's/addObserver\(self, selector: #selector\(([A-Za-z]+)\), name: ([.A-Za-z]+), object: nil\)/addObserver(forName: \2, object: nil, queue: .main) { [weak self] in self?.\1($0) }/' "$1"; }
FROM="$GAME/Sources/${APP:-${MODULE}App}"
TO="$NEW/package/Sources"
APP="$TO/${MODULE}Web"

for m in BBCFrame BBCController BBCHighScores; do web "$KIT/Sources/$m/$m.swift" > "$TO/$m/$m.swift"; done
# How soft and dark the picture behind a title page is; the page does the blurring. Older releases have none.
{ echo 'import AppleShims'; echo 'public enum TitleBackdrop {'
  grep -hE '^    public static let (blur|fade|linearFade): ' "$KIT/Sources/BBCFrame/TitleBackdrop.swift" 2>/dev/null || echo '    public static let blur: Float = 0'
  echo '}'; } > "$TO/BBCFrame/TitleBackdrop.swift"
for f in "$GAME/Sources/${MODULE}Core"/**/*.swift; do web "$f" > "$TO/${MODULE}Core/${f:t}"; done
if [[ "${KIND:-}" == painted ]]; then
# A game that paints its picture with Core Graphics: the files named in APP_FILES, and any parts of others that its take() copies out.
# Foundation's Data is Bytes there, as the Data in AppleShims is only text.
for f in $APP_FILES; do web "$FROM/$f.swift" > "$APP/${f:t}.swift"; done
[[ -z "${functions[take]:-}" ]] || take
perl -pi -e 's/("(?:[^"\\]|\\.)*")|\bData\b/$1 \/\/ "Bytes"/ge' "$TO/${MODULE}Core"/*.swift "$APP"/*.swift          # but not in what a game says
sed -i '' -E -e 's/CharacterSet\(charactersIn/WebCharacters(charactersIn/g' -e 's/: NSEvent([),])/: WebKey\1/g' "$TO/${MODULE}Core"/*.swift "$APP"/*.swift
echo "let gameName = \"$NAME\"" > "$APP/Name.swift"
# The title pages that BBCFrame draws with Core Graphics, in the releases that have them.
for f in StripPicture TitlePage; do [[ ! -f "$KIT/Sources/BBCFrame/$f.swift" ]] || web "$KIT/Sources/BBCFrame/$f.swift" > "$TO/BBCFrame/$f.swift"; done
cp "$KIT_WEB/Sources/Painted/Frame/TitlePages.swift" "$TO/BBCFrame/"
else
for f in GameScene Effects Batch Input Audio; do web "$FROM/$f.swift" > "$APP/$f.swift"; done
# Artwork files the game itself reads something from; the pictures in them are left out, as the atlas has them.
for f in ${USES:-}; do web "$FROM/$f.swift" | sed -E 's/"[A-Za-z0-9+\/=]{200,}"/""/' > "$APP/$f.swift"; done
# The parts of three more files that are not tied to Metal or Core Graphics.
web "$FROM/Renderer.swift" | sed '/^final class Renderer/,$d' > "$APP/FrameData.swift"
web "$FROM/Atlas.swift" | sed -E -e '/^(\/\/\/ (Builds the single|Dual-layer 4096x4096) texture atlas|final class Atlas )/,$d' -e '/^    var ctFont: CTFont/,/^    }/d' > "$APP/AtlasTypes.swift"
[[ ! -f "$FROM/Art.swift" ]] || { echo 'import AppleShims'; web "$FROM/Art.swift" | sed -n '/^struct SplitMix/,/^}/p'; } > "$APP/SplitMix.swift"
fi
if grep -rnE '<< *(3[2-9]|[45][0-9]|6[0-3])' "$TO"; then echo "A shift above needs more than 32 bits" >&2; exit 1; fi

cp "$KIT_WEB"/Sources/AppleShims/*.swift "$TO/AppleShims/"
if [[ "${KIND:-}" == painted ]]; then
  cp "$KIT_WEB"/Sources/Painted/Shims/*.swift "$TO/AppleShims/"
  [[ ! -f "$WEB/shaders.js" ]] || cp "$KIT_WEB"/Sources/Painted/Metal/*.swift "$TO/AppleShims/"          # for one that also draws in 3D
  [[ -z "${THREAD:-}" ]] || cp "$KIT_WEB"/Sources/Painted/Threads/*.swift "$TO/AppleShims/"              # for one with a thread of its own
  cp "$KIT_WEB"/Sources/Painted/Game/*.swift "${JOIN:-$WEB/Join.swift}" "$APP/"
else
  cp "$KIT_WEB"/Sources/Game/*.swift "$WEB/Join.swift" "$APP/"
fi
sed "s/GAME/$MODULE/g" "$KIT_WEB/Package.swift.in" > "$NEW/package/Package.swift"
[[ "${KIND:-}" != painted ]] || sed -i '' 's/dependencies: \["AppleShims", "BBCHighScores"\]/dependencies: ["AppleShims", "BBCFrame", "BBCHighScores"]/' "$NEW/package/Package.swift"
# Only files that have changed are replaced, so that Swift need not compile the rest again.
rsync -rc --delete "$NEW/package/" "$BUILD/package/"

# ---- Artwork: drawn once on this Mac by the game's own code.
# Builds the program in $NEW/exporter, with what it needs, and runs it.
exporter() {
PARTS='' NEEDS=''
# The artwork may use the game's own data (its Core), which may keep high scores, and lettering drawn by BBCGameKit.
for m in "${MODULE}Core" BBCHighScores BBCFrame; do
  grep -rq "^import $m$" "$NEW/exporter/Sources" || continue
  [[ $m == *Core ]] && from="$GAME/Sources/$m" || from="$KIT/Sources/$m"
  cp -R "$from" "$NEW/exporter/Sources/$m"
  chmod -R u+w "$NEW/exporter/Sources/$m"
  needs=''
  [[ $m == *Core ]] && grep -rq '^import BBCHighScores$' "$from" && needs='"BBCHighScores"'
  PARTS+=".target(name: \"$m\", dependencies: [$needs]), "
  NEEDS+="\"$m\", "
done
PARTS="[$PARTS.executableTarget(name: \"Exporter\", dependencies: [${NEEDS%, }])]"
echo "// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: \"Exporter\", platforms: [.macOS(.v14)], targets: $PARTS)" > "$NEW/exporter/Package.swift"
rsync -rc --delete "$NEW/exporter/" "$BUILD/exporter/"
rm -rf "$NEW"
# Without this, a game that keeps pictures in a dictionary would have them in a different order each time.
SWIFT_DETERMINISTIC_HASHING=1 swift run -c release --package-path "$BUILD/exporter" --scratch-path "$BUILD/.exporter" Exporter "$@"
}
if [[ "${KIND:-}" == painted ]]; then
# Or, for a painted game, the files it reads, just as they are, and its lettering.
rm -rf "$BUILD/made"
mkdir -p "$BUILD/packer" "$BUILD/made"
if [[ -f "$WEB/Export.swift" ]]; then
# And any pictures its own code draws, by the program Export.swift, which puts them in the folder it is given.
for f in ${ART:-}; do cp "$FROM/$f.swift" "$NEW/exporter/Sources/Exporter/"; done
[[ -z "${functions[take_art]:-}" ]] || take_art "$NEW/exporter/Sources/Exporter"
cp "$WEB/Export.swift" "$NEW/exporter/Sources/Exporter/main.swift"
exporter "$BUILD/made" "$GAME"
fi
rm -rf "$NEW"
swiftc -O "$KIT_WEB/Sources/Painted/Exporter/main.swift" -o "$BUILD/packer/pack"
"$BUILD/packer/pack" "$BUILD" "$GAME" --files ${FILES:-} --fonts $FONTS --glyphs ${GLYPHS:-} --pictures ${PICTURES:-} "$BUILD/made=."
else
cp "$KIT_WEB/Sources/Exporter/main.swift" "$NEW/exporter/Sources/Exporter/"
sed -E 's/^    private(\(set\))? (var|let) /    \2 /' "$FROM/Atlas.swift" > "$NEW/exporter/Sources/Exporter/Atlas.swift"    # so that the exporter can read it
for f in $ART; do cp "$FROM/$f.swift" "$NEW/exporter/Sources/Exporter/"; done
[[ ! -f "$WEB/Export.swift" ]] || cp "$WEB/Export.swift" "$NEW/exporter/Sources/Exporter/"
exporter "$BUILD"
fi
gzip -9 -n -c "$BUILD/atlas.raw" > "$SITE/atlas.bin"
LAYERS=("$SITE/atlas.bin")
if [[ "$(head -1 "$BUILD/atlas.txt")" == *normals ]]; then
  gzip -9 -n -c "$BUILD/normals.raw" > "$SITE/normals.bin"
  LAYERS+=("$SITE/normals.bin")
fi
cp "$BUILD/atlas.txt" "$SITE/atlas.txt"
PICTURED=false
if [[ "${KIND:-}" == painted && -f "$BUILD/pictures.bin" ]]; then
  cp "$BUILD/pictures.bin" "$SITE/"
  LAYERS+=("$SITE/pictures.bin")
  PICTURED=true
fi

# ---- The program, made smaller by binaryen.
wasm() { "$SWIFT" build -c release --swift-sdk "$SDK" --package-path "$BUILD/package" --scratch-path "$BUILD/.build" ${=SIMD:+-Xcc -msimd128} ${=THREAD:+-Xlinker --export=__stack_pointer} "$@"; }
wasm
cp "$(wasm --show-bin-path)/${MODULE}Web.wasm" "$BUILD/$ID.wasm"
[[ -x "$TOOLS/node_modules/.bin/wasm-opt" ]] || npm install --silent --no-fund --no-audit --prefix "$TOOLS" binaryen
# A thread's sleep has to be able to stop everything that may be going on at the time: asyncify adds that to every function that could be.
SLEEPS=()
[[ -z "${THREAD:-}" ]] || SLEEPS=(--asyncify --pass-arg=asyncify-imports@env.js_wait ${AWAKE:+--pass-arg=asyncify-removelist@$AWAKE} -O3)
"$TOOLS/node_modules/.bin/wasm-opt" -O3 $SLEEPS --enable-bulk-memory --enable-sign-ext --enable-nontrapping-float-to-int --enable-mutable-globals --enable-multivalue --enable-reference-types --strip-debug --strip-producers ${SIMD:+--enable-simd} "$BUILD/$ID.wasm" -o "$BUILD/$ID.opt.wasm"
gzip -9 -n -c "$BUILD/$ID.opt.wasm" > "$SITE/$ID.bin"

# ---- The page. ?v=BUILD becomes a mark made from the contents, so browsers fetch new files after a change and keep old ones.
RENDER=("$KIT_WEB/page/render.js")
[[ "${KIND:-}" != painted ]] || RENDER+=("$KIT_WEB/painted/render.js")          # instead of that one
SCENES=() HAS_SCENES=false
[[ ! -f "$WEB/shaders.js" ]] || SCENES=("$KIT_WEB/painted/metal.js" "$WEB/shaders.js") HAS_SCENES=true
V=$(cat "$KIT_WEB"/page/* "${RENDER[@]:1}" "${SCENES[@]}" "$WEB/look.js" "${LAYERS[@]}" "$SITE/atlas.txt" "$SITE/$ID.bin" | shasum | cut -c1-10)
for f in "$KIT_WEB"/page/{game,speaker}.js "${RENDER[-1]}" "${SCENES[@]}" "$WEB/look.js"; do sed -e "s/?v=BUILD/?v=$V/g" -e "s/HAS_PICTURES/$PICTURED/" -e "s/HAS_SCENES/$HAS_SCENES/" "$f" > "$SITE/${f:t}"; done
grep -qs 'contains(\.control)' "$FROM/Input.swift" && ctrl=' data-ctrl' || ctrl=''       # whether Ctrl is a key in this game
sed -e "s/?v=BUILD/?v=$V/g" -e "s/CTRL_KEY/$ctrl/" -e "s/GAME_ID/$ID/g" -e "s/GAME/$NAME/g" "$KIT_WEB/page/index.html" > "$SITE/index.html"
sed "s|connect-src 'self'|&${FETCHES:+ $FETCHES}|" "$KIT_WEB/page/htaccess" > "$SITE/.htaccess"          # FETCHES: another site a game reads something from
for f in ${NOTICES:-}; do cp "$GAME/$f" "$SITE/$f.txt"; done        # licences that must go with the game
echo "Build $V"
ls -lA "$SITE"
