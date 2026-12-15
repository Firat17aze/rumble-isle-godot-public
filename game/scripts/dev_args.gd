# Dev options: the command line's (after --), plus res://dev_args.txt when a build carries one (phone
# soak builds: tools/run-ios.sh ARGS="..." writes it; a phone launch cannot be trusted to pass them).
class_name DevArgs

static var _list: PackedStringArray
static var _read := false

static func list() -> PackedStringArray:
	if not _read:
		_read = true
		_list = OS.get_cmdline_user_args()
		if FileAccess.file_exists("res://dev_args.txt"):
			# (Such a build takes others from Documents/dev_args.txt: new options without a new build, tools/phone-run.sh.)
			var file := "user://dev_args.txt" if FileAccess.file_exists("user://dev_args.txt") else "res://dev_args.txt"
			for arg in FileAccess.get_file_as_string(file).split(" ", false):
				_list.append(arg.strip_edges())
			# (For this start only: whoever opens the app by hand afterwards gets the normal game, not the test again.)
			if file.begins_with("user://"):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	return _list

## A test is over. On the Mac the game quits; an iPhone app can't, and stood still on its last picture (the owner took it
## for a freeze, 12-15): there it starts again without the options, as the normal game. --then=A;B;C: with those instead
## (a second part; on the Mac too).
static func over(tree: SceneTree) -> void:
	var next: PackedStringArray = []
	for arg in list():
		if arg.begins_with("--then="):
			next = arg.substr(7).split(";", false)
	if next.is_empty() and not OS.has_feature("mobile"):
		tree.quit()
		return
	_list = next
	tree.current_scene.call_deferred("_restart")

## A phone test build opened by hand (no test is running): only then does it look for the Mac's test server.
static func by_hand() -> bool:
	return FileAccess.file_exists("res://dev_args.txt") and Array(list()).all(func(a: String) -> bool: return a in ["--dev-build", "--log-hitches", "--mute", "--no-whats-new"])

## The app started again (App.restart, a new language): what the options did at the first start is done.
static func restarted() -> void:
	var rest: PackedStringArray = []
	for arg in list():
		if not ["--open=", "--settings-tap=", "--bug-tap=", "--tap-at=", "--drag-at=", "--lang="].any(func(a: String) -> bool: return arg.begins_with(a)):
			rest.append(arg)
	_list = rest
