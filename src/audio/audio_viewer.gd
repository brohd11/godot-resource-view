#! namespace ResourceView class AudioViewer
extends VBoxContainer
## Play/seek preview for an audio file. Files without an import (outside res, or .gdignore'd)
## have wav/ogg/mp3 decoded straight from disk.

const Icons = preload("uid://c85bmi3arnaty") #! resolve UIRuntime.Icons
const WaveformView = preload("uid://cid08dq2whop5") #! resolve ResourceView.WaveformView

const EXTERNAL_EXTENSIONS = ["wav", "ogg", "mp3"]
const TOGGLE_OFF_ALPHA = 0.45
## Used when the theme has no Editor/background color.
const WELL_FALLBACK_COLOR = Color(0, 0, 0, 0.25)

## Autoplay or loop was toggled, from its button or in code; hosts persist them.
signal settings_changed

## Start playing as soon as set_path loads a stream.
var autoplay:= false:
	set(value):
		autoplay = value
		_sync_toggle(_autoplay_button, value)
		settings_changed.emit()
## Replay from the start when playback ends.
var loop:= false:
	set(value):
		loop = value
		_sync_toggle(_loop_button, value)
		settings_changed.emit()

var _player:AudioStreamPlayer
var _play_button:Button
var _seek_slider:HSlider
var _time_label:Label
var _icon:TextureRect
var _waveform:WaveformView
var _waveform_well:Control
var _autoplay_button:Button
var _loop_button:Button
var _status_label:Label
var _seeking:= false


static func load_stream(path:String) -> AudioStream:
	if path.begins_with("res://") and ResourceLoader.exists(path, "AudioStream"):
		return load(path) as AudioStream
	match path.get_extension().to_lower():
		"wav": return AudioStreamWAV.load_from_file(path)
		"ogg": return AudioStreamOggVorbis.load_from_file(path)
		"mp3": return AudioStreamMP3.load_from_file(path)
	return null


func _ready() -> void:
	# The waveform, or this icon when the stream couldn't load.
	_icon = TextureRect.new()
	add_child(_icon)
	_icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.texture = Icons.get_icon(&"AudioStreamPlayer")
	_icon.hide()
	# The waveform sits in a dark, inset well so it doesn't run into the panel's edges.
	var margin = MarginContainer.new()
	for side in [&"margin_left", &"margin_top", &"margin_right", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 4)
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(margin)
	var well = PanelContainer.new()
	var well_style = StyleBoxFlat.new()
	well_style.bg_color = get_theme_color(&"background", &"Editor") if has_theme_color(&"background", &"Editor") else WELL_FALLBACK_COLOR
	well_style.set_corner_radius_all(4)
	well_style.set_content_margin_all(6)
	well.add_theme_stylebox_override(&"panel", well_style)
	margin.add_child(well)
	_waveform_well = margin
	_waveform = WaveformView.new()
	well.add_child(_waveform)
	_waveform.seek_requested.connect(_on_waveform_seek)

	_status_label = Label.new()
	add_child(_status_label)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.hide()

	var controls = HBoxContainer.new()
	add_child(controls)
	_play_button = Button.new()
	controls.add_child(_play_button)
	_play_button.flat = true
	_play_button.pressed.connect(_on_play_pressed)
	_seek_slider = HSlider.new()
	controls.add_child(_seek_slider)
	_seek_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seek_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_seek_slider.step = 0.01
	_seek_slider.drag_started.connect(func(): _seeking = true)
	_seek_slider.drag_ended.connect(_on_seek_drag_ended)
	_seek_slider.value_changed.connect(func(_value): _update_time_label())
	_time_label = Label.new()
	controls.add_child(_time_label)
	_autoplay_button = _new_toggle(&"AutoPlay", "Play on selection", func(on): autoplay = on)
	controls.add_child(_autoplay_button)
	_sync_toggle(_autoplay_button, autoplay)
	_loop_button = _new_toggle(&"Loop", "Loop", func(on): loop = on)
	controls.add_child(_loop_button)
	_sync_toggle(_loop_button, loop)

	_player = AudioStreamPlayer.new()
	add_child(_player)
	_player.finished.connect(_on_finished)
	_update_controls()


## [param allow_autoplay] false skips Autoplay, e.g. when the host re-shows the same file.
func set_path(path:String, allow_autoplay:=true) -> void:
	clear()
	var stream = load_stream(path)
	_player.stream = stream
	_status_label.visible = stream == null
	_status_label.text = "Couldn't load audio."
	_seek_slider.max_value = stream.get_length() if stream else 0.0
	_waveform.set_stream(path, stream)
	_waveform_well.visible = stream != null
	_icon.visible = stream == null
	if autoplay and allow_autoplay and stream != null:
		_player.play()
	_update_controls()


func clear() -> void:
	if not is_instance_valid(_player):
		return
	_player.stop()
	_player.stream = null
	_seek_slider.set_value_no_signal(0.0)
	_waveform.clear()
	_update_controls()


func _exit_tree() -> void:
	clear()


func _process(_delta: float) -> void:
	if _player.playing and not _seeking:
		_seek_slider.set_value_no_signal(_player.get_playback_position())
		_update_time_label()


func _on_play_pressed() -> void:
	if _player.playing:
		_player.stop()
	elif _player.stream:
		_player.play(_seek_slider.value)
	_update_controls()


func _on_finished() -> void:
	# Replaying here loops wav, ogg and mp3 alike, without each stream type's own loop settings.
	if loop and _player.stream != null:
		_player.play(0.0)
		return
	_seek_slider.set_value_no_signal(0.0)
	_update_controls()


# Clicking the waveform: seek while playing, else start from there on the next play.
func _on_waveform_seek(seconds:float) -> void:
	_seek_slider.set_value_no_signal(seconds)
	if _player.playing:
		_player.seek(seconds)
	_update_time_label()


func _on_seek_drag_ended(_changed:bool) -> void:
	_seeking = false
	if _player.playing:
		_player.seek(_seek_slider.value)
	_update_time_label()


func _update_controls() -> void:
	var playing = _player.playing
	_play_button.icon = Icons.get_icon(&"Stop" if playing else &"Play")
	_play_button.disabled = _player.stream == null
	_seek_slider.editable = _player.stream != null
	set_process(playing)
	_update_time_label()


func _update_time_label() -> void:
	_time_label.text = "%s / %s" % [_format_time(_seek_slider.value), _format_time(_seek_slider.max_value)]
	if is_instance_valid(_waveform):
		_waveform.position_seconds = _seek_slider.value


func _new_toggle(icon_name:StringName, tooltip:String, on_toggled:Callable) -> Button:
	var button = Button.new()
	button.flat = true
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.icon = Icons.get_icon(icon_name)
	if button.icon == null:
		button.text = tooltip
	button.tooltip_text = tooltip
	button.toggled.connect(on_toggled)
	return button


# Dimmed when off: a flat button's pressed state is invisible in the default (runtime) theme.
func _sync_toggle(button:Button, on:bool) -> void:
	if not is_instance_valid(button):
		return
	button.set_pressed_no_signal(on)
	button.self_modulate.a = 1.0 if on else TOGGLE_OFF_ALPHA


static func _format_time(seconds:float) -> String:
	return "%d:%02d" % [floori(seconds / 60.0), int(seconds) % 60]
