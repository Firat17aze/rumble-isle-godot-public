# The game's three fonts with every language's letters in one file each (live loads them as separate
# unicode-range files: base.css, skin.css @font-face): the first file's line metrics stay, so nothing
# moves in English.   python3 tools/bake/merge-fonts.py   (build/live/public/fonts -> game/ui)
# then  godot --headless --path game -s ../tools/bake/font-widths.gd   (no English width may change: kerning)
import tempfile
from fontTools.ttLib import TTFont
from fontTools import subset
from fontTools.merge import Merger, Options

TMP = tempfile.mkdtemp()
SRC = "build/live/public/fonts/"
SETS = {
    "mplus-rounded-1c-500-latin": ["mplus-rounded-1c-500-latin-ext", "mplus-rounded-1c-500-cyrillic"],
    "mplus-rounded-1c-700-latin": ["mplus-rounded-1c-700-latin-ext", "mplus-rounded-1c-700-cyrillic"],
    "rumble-display": ["mplus-rounded-1c-900-cyrillic"],
}
for name, more in SETS.items():
    files = []
    have = set()
    for i, f in enumerate([name] + more):
        font = TTFont(SRC + f + ".woff2")
        font.flavor = None
        # Only the letters the files before it lack, as the pages' unicode-range does: the joiner keeps a
        # second space (the Cyrillic file's is wider) and swaps it in inside sentences.
        mine = set(font.getBestCmap()) - have
        have |= mine
        if i > 0:
            options = subset.Options()
            options.layout_features = ["*"]
            options.notdef_outline = True
            cut = subset.Subsetter(options)
            cut.populate(unicodes=mine)
            cut.subset(font)
        # (Outlines only: the hinting programs can't be joined, and the game draws unhinted at 2-3x.)
        for tag in ("fpgm", "prep", "cvt ", "gasp", "hdmx", "VDMX", "LTSH", "DSIG", "vhea", "vmtx", "meta", "STAT"):
            if tag in font:
                del font[tag]
        for glyph in font["glyf"].glyphs.values() if "glyf" in font else []:
            glyph.expand(font["glyf"])
            if hasattr(glyph, "program"):
                glyph.removeHinting()
        out = "%s/%d.ttf" % (TMP, i)
        font.save(out)
        files.append(out)
    first = TTFont(files[0])
    merged = Merger(options=Options(drop_tables=["vmtx", "vhea"])).merge(files)
    for table, keys in {"hhea": ["ascent", "descent", "lineGap"], "OS/2": ["sTypoAscender", "sTypoDescender", "sTypoLineGap", "usWinAscent", "usWinDescent"]}.items():
        for key in keys:
            setattr(merged[table], key, getattr(first[table], key))
    was, now = first.getBestCmap(), merged.getBestCmap()
    wrong = [c for c, g in was.items() if first["hmtx"][g] != merged["hmtx"][now[c]]]
    assert not wrong, wrong
    # French numbers group with a narrow space (U+202F) the files lack: it takes the plain space's glyph.
    for part in merged["cmap"].tables:
        if part.isUnicode():
            part.cmap.setdefault(0x202F, now[0xA0])
    merged.flavor = "woff2"
    merged.save("game/ui/%s.woff2" % name)
    print(name, len(was), "->", len(now), "letters")
