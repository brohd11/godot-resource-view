extends RefCounted

## WaveformView: peaks decoded from a generated wav (1 s full-scale sine, then 1 s silence), the
## async path and the per-file cache.

const WaveformView = preload("res://addons/_lib/resource_view/src/audio/waveform_view.gd")

static var _checks:int
static var _failures:Array[String]


static func run_tests() -> Dictionary:
	_checks = 0
	_failures = []
	var stream = _make_stream()
	var peaks = WaveformView.compute_peaks(stream, 100)
	_check("one peak per bucket", peaks.size() == 100)
	var loud = true
	var quiet = true
	for i in range(5, 45):
		loud = loud and peaks[i].y > 0.9 and peaks[i].x < -0.9
	for i in range(55, 95):
		quiet = quiet and absf(peaks[i].x) < 0.01 and absf(peaks[i].y) < 0.01
	_check("the sine half is full scale", loud)
	_check("the silent half is flat", quiet)
	_check("no stream, no peaks", WaveformView.compute_peaks(null).is_empty() and WaveformView.compute_peaks(AudioStreamWAV.new()).is_empty())

	var tree = Engine.get_main_loop() as SceneTree
	var path = ProjectSettings.globalize_path("user://waveform_test.wav")
	stream.save_to_wav(path)
	var from_file = AudioStreamWAV.load_from_file(path)
	var view = WaveformView.new()
	view.size = Vector2(300, 80)
	tree.root.add_child(view)
	view.set_stream(path, from_file)
	_check("decodes in the background", view.is_loading())
	await _wait_until(func(): return not view.is_loading(), 5.0)
	_check("peaks arrive", not view.is_loading() and view.get_peaks().size() == WaveformView.BUCKETS)
	view.set_stream(path, from_file)
	_check("a second visit is cached", not view.is_loading() and view.get_peaks().size() == WaveformView.BUCKETS)
	var seeks = []
	view.seek_requested.connect(func(seconds): seeks.append(seconds))
	var click = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(150, 40)
	view._gui_input(click)
	_check("clicking seeks to that point", seeks.size() == 1 and absf(seeks[0] - 1.0) < 0.05 and absf(view.position_seconds - 1.0) < 0.05)
	view.clear()
	_check("clear empties it", view.get_peaks().is_empty() and view.length == 0.0)
	view.queue_free()
	DirAccess.remove_absolute(path)
	await tree.process_frame
	var output:Array = ["ResourceView waveform: %d checks, %d failures" % [_checks, _failures.size()]]
	output.append_array(_failures)
	return {"result": _failures.size(), "output": output, "completed": true}


static func _make_stream() -> AudioStreamWAV:
	var rate = 22050
	var data = PackedByteArray()
	data.resize(rate * 2 * 2) # 2 s, 16-bit mono
	for i in rate:
		data.encode_s16(i * 2, int(sin(TAU * 440.0 * i / rate) * 32767))
	var stream = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = data
	return stream

static func _wait_until(condition:Callable, timeout:float) -> void:
	var tree = Engine.get_main_loop() as SceneTree
	var start = Time.get_ticks_msec()
	while not condition.call() and Time.get_ticks_msec() - start < timeout * 1000:
		await tree.create_timer(0.05).timeout

static func _check(name:String, passed:bool) -> void:
	_checks += 1
	if not passed:
		_failures.append("FAIL: " + name)
