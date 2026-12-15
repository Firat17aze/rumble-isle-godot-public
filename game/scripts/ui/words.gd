# The game's words in the player's language (live src/i18n): the English text is the key into the
# language's table (res://sim/locales/CODE.json, live's own files); a word the table lacks shows in
# English. The JavaScript gets the same table before it starts (SimBridge).
class_name Words
extends RefCounted

## i18n LANGUAGES: each in its own name.
const LANGUAGES := [["en", "English"], ["az", "Azərbaycanca"], ["tr", "Türkçe"], ["ru", "Русский"],
	["es", "Español"], ["pt", "Português"], ["de", "Deutsch"], ["fr", "Français"]]

static var code := "en"
static var table := {}

## preferredLanguage: the saved choice, else the first of the phone's languages the game has, else
## English. Dev: --lang=de.
static func preferred() -> String:
	var codes: Array = LANGUAGES.map(func(l: Array) -> String: return l[0])
	for arg in DevArgs.list():
		if arg.begins_with("--lang="):
			return arg.substr(7)
	var saved := str(GameSettings.get_value("language"))
	if saved in codes:
		return saved
	for tag in DeviceInfo.languages():
		var base := str(tag).to_lower().replace("_", "-").get_slice("-", 0)
		if base in codes:
			return base
	return "en"

## Before any screen or the JavaScript starts.
static func load_language() -> void:
	code = preferred()
	table = {}
	if code != "en":
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://sim/locales/%s.json" % code))
		if parsed is Dictionary:
			table = parsed
		else:
			push_error("no words for " + code)
			code = "en"

static func name_of(of := code) -> String:
	for l in LANGUAGES:
		if l[0] == of:
			return l[1]
	return "English"

## t(): the language's version of an English text, its {names} filled in (whole numbers the language's way).
static func t(english: String, params := {}) -> String:
	var s := str(table.get(english, english))
	if params.is_empty():
		return s
	var filled := {}
	for key in params:
		filled[key] = number(params[key]) if params[key] is int else params[key]
	return s.format(filled)

## text-transform: uppercase, by the language's own rules (Turkish i -> İ, German ß -> SS).
static func upper(s: String) -> String:
	return TextServerManager.get_primary_interface().string_to_upper(s, code)

## tn(): a count with its noun, tn(3, "{n} kill", "{n} kills"). The table's forms come in plural-rule
## order, one first (Russian: one, few, many, other; the rest: one, other; whole numbers here).
static func tn(count: int, one: String, other: String) -> String:
	var entry := str(table.get(one + "|" + other, ""))
	var alone := count <= 1 if code in ["pt", "fr"] else count == 1
	var form := one if count == 1 else other
	if entry != "":
		var forms := entry.split("|")
		var i := 0 if alone else forms.size() - 1
		if code == "ru":
			var tens := count % 100
			i = 2
			if count % 10 == 1 and tens != 11:
				i = 0
			elif count % 10 in [2, 3, 4] and not (tens in [12, 13, 14]):
				i = 1
			i = mini(i, forms.size() - 1)
		form = forms[i]
	return form.replace("{n}", number(count))

## A number the language's way (live's toLocaleString / i18n numbers): 1,265 · de 1.265 · ru 1 265 ·
## es 1265 but 12.650. The wallets and ranked points are always written "1,265" (grouped).
static func number(n: int) -> String:
	if code == "es" and absi(n) < 10000:
		return str(n)
	return grouped(n, {"en": ",", "ru": "\u00a0", "fr": "\u202f"}.get(code, "."))

static func grouped(n: int, mark := ",") -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = mark + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
