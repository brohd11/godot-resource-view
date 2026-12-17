#! namespace ResourceView class WaveformView
extends Control
## An audio stream's waveform with a playhead; click or drag to seek. Peaks are decoded with
## AudioStreamPlayback.mix_audio on a worker thread (any stream type, no editor needed) and
## cached per file, so revisiting a file draws at once.

signal seek_requested(seconds:float)

const BUCKETS = 1024
const CHUNK_FRAMES = 4096
## Peak search reads at most this many frames (decoding still covers the whole stream).
const MAX_READ_FRAMES = 2000000
const CACHE_SIZE = 64
const DEFAULT_ACCENT = Color(0.34, 0.62, 1.0)

static var _cache:Dictionary = {} # "path|mtime" -> PackedVector2Array

## Playhead, in seconds.
var position_seconds:= 0.0:
	set(value):
		position_seconds = value
		queue_redraw()
var length:= 0.0

var _peaks:= PackedVector2Array()
var _loading:= false
var _token:= 0
var _tasks:Array[int] = []
var _mutex:= Mutex.new()
var _results:Array = [] # [token, cache key, peaks], from worker threads


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.y = 48
	set_process(not _tasks.is_empty())

func _notification(what:int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for task_id in _tasks:
			WorkerThreadPool.wait_for_task_completion(task_id)

## Starts showing [param stream]; [param path] keys the cache ("" for no caching).
func set_stream(path:String, stream:AudioStream) -> void:
	_token += 1
	_peaks = PackedVector2Array()
	position_seconds = 0.0
	length = stream.get_length() if stream != null else 0.0
	_loading = false
	if stream == null or length <= 0.0:
		queue_redraw()
		return
	var key = "" if path.is_empty() else "%s|%d" % [path, FileAccess.get_modified_time(path)]
	if _cache.has(key):
		_peaks = _cache[key]
		queue_redraw()
		return
	_loading = true
	_tasks.append(WorkerThreadPool.add_task(_compute_task.bind(stream, _token, key), false, "ResourceView waveform"))
	set_process(true)
	queue_redraw()

func clear() -> void:
	set_stream("", null)

func is_loading() -> bool:
	return _loading

func get_peaks() -> PackedVector2Array:
	return _peaks


## (min, max) of the mono mix per bucket, in -1..1. Empty for a null or empty stream.
static func compute_peaks(stream:AudioStream, buckets:int = BUCKETS) -> PackedVector2Array:
	var peaks = PackedVector2Array()
	if stream == null or buckets <= 0:
		return peaks
	var total = int(stream.get_length() * AudioServer.get_mix_rate())
	if total <= 0:
		return peaks
	var playback = stream.instantiate_playback()
	if playback == null:
		return peaks
	playback.start(0.0)
	peaks.resize(buckets)
	peaks.fill(Vector2.ZERO)
	var frames_per_bucket = float(total) / buckets
	var stride = maxi(1, total / MAX_READ_FRAMES)
	var read = 0
	while read < total:
		var chunk:PackedVector2Array = playback.mix_audio(1.0, mini(CHUNK_FRAMES, total - read))
		var count = chunk.size()
		if count == 0:
			break
		var i = 0
		while i < count:
			var frame = chunk[i]
			var value = (frame.x + frame.y) * 0.5
			var bucket = mini(int((read + i) / frames_per_bucket), buckets - 1)
			var peak = peaks[bucket]
			if value < peak.x:
				peak.x = value
			if value > peak.y:
				peak.y = value
			peaks[bucket] = peak
			i += stride
		read += count
	return peaks


# Worker thread.
func _compute_task(stream:AudioStream, token:int, key:String) -> void:
	var peaks = compute_peaks(stream)
	_mutex.lock()
	_results.append([token, key, peaks])
	_mutex.unlock()

func _process(_delta:float) -> void:
	_mutex.lock()
	var results = _results
	_results = []
	_mutex.unlock()
	for result in results:
		if not result[1].is_empty():
			_cache[result[1]] = result[2]
			while _cache.size() > CACHE_SIZE:
				_cache.erase(_cache.keys()[0])
		if result[0] == _token:
			_peaks = result[2]
			_loading = false
			queue_redraw()
	for task_id in _tasks.duplicate():
		if WorkerThreadPool.is_task_completed(task_id):
			WorkerThreadPool.wait_for_task_completion(task_id)
			_tasks.erase(task_id)
	if _tasks.is_empty() and _results.is_empty():
		set_process(false)


func _draw() -> void:
	var font_color = get_theme_color(&"font_color", &"Label")
	if _loading:
		_draw_centered_text("Loading waveform…", font_color * Color(1, 1, 1, 0.6))
		return
	if _peaks.is_empty() or size.x < 1:
		return
	var accent = get_theme_color(&"accent_color", &"Editor") if has_theme_color(&"accent_color", &"Editor") else DEFAULT_ACCENT
	var rest = font_color * Color(1, 1, 1, 0.55)
	var mid = size.y * 0.5
	var half = size.y * 0.45
	var played_x = position_seconds / length * size.x if length > 0.0 else 0.0
	var columns = int(size.x)
	var points = PackedVector2Array()
	var colors = PackedColorArray()
	points.resize(columns * 2)
	colors.resize(columns)
	var count = _peaks.size()
	for x in columns:
		var first = int(float(x) / columns * count)
		var last = maxi(first + 1, int(float(x + 1) / columns * count))
		var low = 0.0
		var high = 0.0
		for b in range(first, mini(last, count)):
			low = minf(low, _peaks[b].x)
			high = maxf(high, _peaks[b].y)
		points[x * 2] = Vector2(x + 0.5, mid - high * half)
		points[x * 2 + 1] = Vector2(x + 0.5, mid - low * half + 1.0) # at least 1 px, so silence shows
		colors[x] = accent if x < played_x else rest
	draw_multiline_colors(points, colors)
	draw_line(Vector2(played_x, 0), Vector2(played_x, size.y), font_color, 1.0)

func _draw_centered_text(text:String, color:Color) -> void:
	var font = get_theme_default_font()
	var font_size = get_theme_default_font_size()
	var text_size = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var pos = (size - text_size) * 0.5 + Vector2(0, font.get_ascent(font_size))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

func _gui_input(event:InputEvent) -> void:
	var seek = false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		seek = true
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		seek = true
	if seek and length > 0.0 and size.x > 0:
		position_seconds = clampf(event.position.x / size.x, 0.0, 1.0) * length
		seek_requested.emit(position_seconds)
		accept_event()
