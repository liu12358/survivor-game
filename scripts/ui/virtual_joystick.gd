# VirtualJoystick - 全屏自适应触屏虚拟摇杆 + 精致暂停按钮
# 任意空白处按下即可唤出摇杆拖动移动（单手/双手皆可，右上角暂停按钮除外）
# 同时支持触屏事件与鼠标拖拽模拟，暂停/模态面板打开时自动重置防卡键
extends CanvasLayer

const MAX_RADIUS: float = 72.0
const DEADZONE: float = 0.08

var _touch_index: int = -1
var _start_pos: Vector2 = Vector2.ZERO
var _direction: Vector2 = Vector2.ZERO

var _base: TextureRect
var _knob: TextureRect
var _idle_hint: TextureRect
var _pause_btn: Button


func _ready() -> void:
	layer = 12
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("joystick")
	_build_ui()


func get_direction() -> Vector2:
	if get_tree().paused or GameState.is_paused or GameState.modal_active or GameState.is_game_over or GameState.tutorial_active:
		if _touch_index != -1 or _direction != Vector2.ZERO:
			_reset()
		return Vector2.ZERO
	return _direction


func _process(_delta: float) -> void:
	if (get_tree().paused or GameState.modal_active or GameState.is_game_over) and _touch_index != -1:
		_reset()
	if _pause_btn:
		_pause_btn.visible = not (GameState.modal_active or GameState.is_game_over)


func _build_ui() -> void:
	# 左下角淡雅常驻摇杆引导环（仅移动端/触屏时提示，按下拖动时隐藏）
	_idle_hint = _make_ring(108, Color(0.55, 0.78, 1.0, 0.18), 3)
	_idle_hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_idle_hint.offset_left = 48
	_idle_hint.offset_top = -170
	_idle_hint.offset_right = 156
	_idle_hint.offset_bottom = -62
	_idle_hint.visible = OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	add_child(_idle_hint)

	# 激活态摇杆外圈（带亮边）+ 内圈发光摇杆头
	_base = _make_ring(144, Color(0.42, 0.72, 1.0, 0.55), 3, Color(0.10, 0.18, 0.34, 0.30))
	_base.visible = false
	add_child(_base)

	_knob = _make_ring(60, Color(0.85, 0.96, 1.0, 0.95), 2, Color(0.35, 0.68, 1.0, 0.78))
	_knob.visible = false
	add_child(_knob)

	# 右上角精致圆角暂停按钮（留出顶部经验条与全面屏安全区边距）
	var sm := UITheme.get_safe_margins(get_viewport())
	var r_pad := 14.0 + float(sm["right"])
	var t_pad := 18.0 + float(sm["top"])
	_pause_btn = Button.new()
	_pause_btn.text = "⏸"
	_pause_btn.add_theme_font_size_override("font_size", 22)
	_pause_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_pause_btn.offset_left = -r_pad - 50.0
	_pause_btn.offset_top = t_pad
	_pause_btn.offset_right = -r_pad
	_pause_btn.offset_bottom = t_pad + 48.0
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.10, 0.14, 0.24, 0.82)
	st.border_width_left = 2
	st.border_width_right = 2
	st.border_width_top = 2
	st.border_width_bottom = 2
	st.border_color = Color(0.42, 0.62, 0.92, 0.65)
	st.corner_radius_top_left = 12
	st.corner_radius_top_right = 12
	st.corner_radius_bottom_left = 12
	st.corner_radius_bottom_right = 12
	_pause_btn.add_theme_stylebox_override("normal", st)
	var hov := st.duplicate()
	hov.bg_color = Color(0.18, 0.25, 0.40, 0.95)
	hov.border_color = Color(0.65, 0.85, 1.0, 0.9)
	_pause_btn.add_theme_stylebox_override("hover", hov)
	_pause_btn.add_theme_stylebox_override("pressed", hov)
	_pause_btn.pressed.connect(_on_pause_pressed)
	add_child(_pause_btn)


func _make_ring(size: int, border_col: Color, border_w: int, fill_col: Color = Color(0, 0, 0, 0)) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = _ring_tex(size, border_col, border_w, fill_col)
	tr.size = Vector2(size, size)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


static var _tex_cache: Dictionary = {}

func _ring_tex(size: int, border_col: Color, border_w: int, fill_col: Color) -> Texture2D:
	var key := "%d_%s_%d_%s" % [size, border_col.to_html(), border_w, fill_col.to_html()]
	if _tex_cache.has(key):
		return _tex_cache[key]
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := (size - 1) * 0.5
	var outer := c - 0.5
	var inner := outer - float(border_w)
	for x in range(size):
		for y in range(size):
			var d := Vector2(x - c, y - c).length()
			if d <= outer:
				if d >= inner:
					img.set_pixel(x, y, border_col)
				elif fill_col.a > 0.0:
					img.set_pixel(x, y, fill_col)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


func _is_blocked_state() -> bool:
	return get_tree().paused or GameState.is_paused or GameState.modal_active or GameState.is_game_over or GameState.tutorial_active


func _is_on_pause_btn(pos: Vector2) -> bool:
	if _pause_btn and _pause_btn.visible:
		return _pause_btn.get_global_rect().grow(10.0).has_point(pos)
	return false


func _input(event: InputEvent) -> void:
	if _is_blocked_state():
		if _touch_index != -1:
			_reset()
		return

	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _touch_index == -1 and not _is_on_pause_btn(touch.position):
				_begin_drag(touch.index, touch.position)
		elif touch.index == _touch_index:
			_reset()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _touch_index:
			_update_drag(drag.position)


func _begin_drag(idx: int, pos: Vector2) -> void:
	_touch_index = idx
	_start_pos = pos
	_direction = Vector2.ZERO
	_base.position = pos - _base.size * 0.5
	_knob.position = pos - _knob.size * 0.5
	_base.visible = true
	_knob.visible = true
	if _idle_hint:
		_idle_hint.visible = false


func _update_drag(pos: Vector2) -> void:
	var delta := pos - _start_pos
	var dist := delta.length()
	if dist < MAX_RADIUS * DEADZONE:
		_direction = Vector2.ZERO
	else:
		_direction = delta / maxf(dist, 0.001)
		if dist < MAX_RADIUS:
			_direction *= dist / MAX_RADIUS
	# 动态跟手：手指拖超出最大半径时，底座轻微跟随，大幅提升手机手感
	if dist > MAX_RADIUS * 1.15:
		var shift := delta.normalized() * (dist - MAX_RADIUS * 1.15)
		_start_pos += shift
		_base.position = _start_pos - _base.size * 0.5
		delta = pos - _start_pos
	_knob.position = _start_pos + delta.limit_length(MAX_RADIUS) - _knob.size * 0.5


func _reset() -> void:
	_touch_index = -1
	_direction = Vector2.ZERO
	if _base:
		_base.visible = false
	if _knob:
		_knob.visible = false


func _on_pause_pressed() -> void:
	# 仅负责"进入暂停"（退出由暂停菜单按钮/ESC 处理）
	if get_tree().paused or GameState.modal_active or GameState.is_game_over or GameState.tutorial_active:
		return
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sfx_ui_click()
		get_node("/root/AudioManager").set_bgm_ducked(true)
	get_tree().paused = true
	GameState.is_paused = true
	EventBus.game_paused.emit()
