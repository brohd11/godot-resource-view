## Flat, unfocusable toolbar button whose icon comes from UIRuntime.Icons, so it works outside the editor.

const Icons = preload("uid://c85bmi3arnaty") #! resolve UIRuntime.Icons

static func create(icon_name:StringName, callable:=Callable(), tooltip:="") -> Button:
	var button = Button.new()
	button.icon = Icons.get_icon(icon_name)
	if button.icon == null:
		button.text = String(icon_name) # no editor theme and nothing registered: keep it usable
	if callable.is_valid():
		button.pressed.connect(callable)
	button.tooltip_text = tooltip
	button.theme_type_variation = &"FlatButton"
	button.focus_mode = Control.FOCUS_NONE
	return button
