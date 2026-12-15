#!/bin/zsh
# The iOS export (Xcode project + .pck) WITH the shader baker: every shader of game/shaders/warmup.tscn and Godot's own
# are compiled for the phone's GPU here, so the phone never stops to compile one (tools/shader-bank.sh).
#   tools/export-ios.sh OUT_DIR [release|debug]
# The baker needs a real renderer, which a --headless editor lacks: the editor runs hidden in the background instead
# (open -g -j: no window on screen, no focus taken). Needs Xcode's Metal toolchain for .metallib binaries
# (xcodebuild -downloadComponent MetalToolchain).
set -e
ROOT=${0:A:h:h}; OUT=${1:?OUT_DIR}; KIND=${2:-release}
OUT=${OUT:A}; mkdir -p $OUT
xcrun -sdk iphoneos metal --version >/dev/null 2>&1 || { echo "Metal toolchain missing: xcodebuild -downloadComponent MetalToolchain"; exit 1; }
grep -q '^reflections/sky_reflections/texture_array_reflections=false' $ROOT/game/project.godot || { echo "texture_array_reflections must be false in project.godot: else the phone uses none of the baked shaders"; exit 1; }
[ -f $ROOT/game/baked/characters/rex.etc2 ] || (cd $ROOT && node tools/assets/character-textures.mjs) || exit 1
grep -q '^application/min_ios_version="16.0"' $ROOT/game/export_presets.cfg || { echo "min_ios_version must be 16.0 in export_presets.cfg (it is what the shaders are baked for, see below)"; exit 1; }
grep -q '^shader_baker/enabled=true' $ROOT/game/export_presets.cfg || { echo "shader_baker/enabled is off in export_presets.cfg"; exit 1; }
# Looks and shop framing worked out ahead of time (BakedLooks, ShopStage): always from the code being exported.
sh $ROOT/tools/bake-looks.sh
sh $ROOT/tools/shop-fits.sh
rm -f $OUT/export.log $OUT/export.err
# The exporter keeps shaders it baked before, under their old IDs, when only the engine's side of an ID changes (the
# rendering settings, the engine's version): then everything is baked anew.
mark=$ROOT/game/.godot/exported/bake-id.txt
id=$( { godot --version; sed -n '/^\[rendering\]/,/^\[autoload\]/p' $ROOT/game/project.godot; grep min_ios $ROOT/game/export_presets.cfg; } | md5 )
[ "$(cat $mark 2>/dev/null)" = "$id" ] || rm -rf $ROOT/game/.godot/exported
if [ "$BAKE" = 0 ]; then
  # Comparisons only: the old way (a --headless editor, so nothing baked).
  godot --headless --path $ROOT/game --export-$KIND "iOS" "$OUT/RumbleIsleGodot.ipa" > $OUT/export.log 2>&1
  [ -d $OUT/RumbleIsleGodot.xcodeproj ] || { echo "Godot export failed: $OUT/export.log"; exit 1; }
  echo "exported $KIND to $OUT WITHOUT baked shaders (BAKE=0)"; exit 0
fi
open -W -g -j -n -a /Applications/Godot.app --stdout $OUT/export.log --stderr $OUT/export.err \
  --args --verbose --path $ROOT/game --export-$KIND "iOS" "$OUT/RumbleIsleGodot.ipa"
[ -d $OUT/RumbleIsleGodot.xcodeproj ] || { echo "Godot export failed: $OUT/export.err"; exit 1; }
grep -q baking_shaders $OUT/export.log || { echo "the shader baker did not run: $OUT/export.log"; exit 1; }
mkdir -p ${mark:h}; echo $id > $mark
# The shaders are baked for iOS 16 (export_presets.cfg min_ios_version): for 15 the baker writes them for Metal's old way
# of binding (no argument buffers), where 4.7.2 draws things with another material's data (the lobby's sand went black).
# The app itself still runs on iOS 15 and on an A12 or older: there the engine refuses them and compiles its own, once.
sed -i '' 's/IPHONEOS_DEPLOYMENT_TARGET = 16.0/IPHONEOS_DEPLOYMENT_TARGET = 15.0/' $OUT/RumbleIsleGodot.xcodeproj/project.pbxproj
python3 $ROOT/tools/pck_shaders.py $OUT/RumbleIsleGodot.pck
baked=$(grep "Storing File" $OUT/export.log | grep -c "shader_cache/SceneForwardMobileShaderRD\|shader_cache/CanvasShaderRD")
echo "exported $KIND to $OUT: $baked game shaders baked"
