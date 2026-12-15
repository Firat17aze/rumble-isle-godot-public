# The joined fonts (merge-fonts.py) against live's own files: the same words must be exactly as wide.
extends SceneTree

const SETS := {"mplus-rounded-1c-500-latin": ["500-latin-ext", "500-cyrillic"], "mplus-rounded-1c-700-latin": ["700-latin-ext", "700-cyrillic"], "rumble-display": ["900-cyrillic"]}
const WORDS := ["Tippe auf freien Boden, um deinen Landeplatz zu setzen", "Tap open ground to set your landing", "PLAY AGAIN", "Wears your rank",
	"AVATAR To Ty LT 1,250", "Größe Überlebt", "Começar já à frente"]
const CYRILLIC := ["КРИСТАЛЛЫ", "ГЛАВНОЕ УТРО", "Королевская битва", "Тяни, чтобы повернуть"]

func _init() -> void:
	var bad := 0
	for name in SETS:
		var joined := _font("res://ui/%s.woff2" % name)
		var source := _font("res://../build/live/public/fonts/%s.woff2" % name)
		var cyrillic := _font("res://../build/live/public/fonts/mplus-rounded-1c-%s.woff2" % SETS[name][-1])
		for pair in [[source, WORDS], [cyrillic, CYRILLIC]]:
			for w in pair[1]:
				# (A word with a space or a comma: those come from the Latin file, live too.)
				for part in (w.split(" ") if pair[0] == cyrillic else [w]):
					var a := _width(pair[0], part.trim_suffix(","))
					var b := _width(joined, part.trim_suffix(","))
					if absf(a - b) > 0.5:
						bad += 1
						print("WIDER %s \"%s\": %.1f -> %.1f" % [name, part, a, b])
	print("FONT WIDTHS OK" if bad == 0 else "%d words changed" % bad)
	quit(1 if bad else 0)

func _font(path: String) -> FontFile:
	var f := FontFile.new()
	f.data = FileAccess.get_file_as_bytes(ProjectSettings.globalize_path(path))
	return f

func _width(f: FontFile, s: String) -> float:
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 200).x
