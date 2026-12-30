# UITheme - 星屑割草统一深空星尘 UI 主题工具
# 提供商业级暗色霓虹卡片、圆角发光按钮、选中胶囊、药丸底衬与动态星空背景
class_name UITheme
extends RefCounted

const BG_DEEP := Color(0.04, 0.06, 0.11, 1.0)
const CARD_BG := Color(0.08, 0.11, 0.19, 0.90)
const CARD_BORDER := Color(0.32, 0.48, 0.78, 0.65)
const ACCENT_BLUE := Color(0.24, 0.58, 0.96)
const ACCENT_PURPLE := Color(0.68, 0.32, 0.88)
const ACCENT_GOLD := Color(0.95, 0.74, 0.22)
const ACCENT_CYAN := Color(0.20, 0.72, 0.78)
const ACCENT_RED := Color(0.78, 0.24, 0.28)
const ACCENT_SLATE := Color(0.30, 0.37, 0.50)


static func make_card_style(bg: Color = CARD_BG, border: Color = CARD_BORDER, radius: int = 14, pad_h: int = 18, pad_v: int = 14, shadow: int = 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_width_left = 2
	s.border_width_right = 2
	s.border_width_top = 2
	s.border_width_bottom = 2
	s.border_color = border
	s.corner_radius_top_left = radius
	s.corner_radius_top_right = radius
	s.corner_radius_bottom_left = radius
	s.corner_radius_bottom_right = radius
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	if shadow > 0:
		s.shadow_size = shadow
		s.shadow_color = Color(0.0, 0.02, 0.08, 0.45)
		s.shadow_offset = Vector2(0, 4)
	return s


static func make_pill_style(bg: Color = Color(0.06, 0.09, 0.16, 0.78), border: Color = Color(0.34, 0.50, 0.76, 0.45), radius: int = 10, pad_h: int = 12, pad_v: int = 6) -> StyleBoxFlat:
	return make_card_style(bg, border, radius, pad_h, pad_v, 4)


static func style_button(btn: Button, accent: Color = ACCENT_BLUE, font_size: int = 16, radius: int = 12, with_hover_scale: bool = true) -> void:
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.85, 0.90, 0.98))
	btn.add_theme_color_override("font_disabled_color", Color(0.48, 0.52, 0.60))

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(accent.r * 0.42, accent.g * 0.42, accent.b * 0.42, 0.92)
	normal.border_width_left = 2
	normal.border_width_right = 2
	normal.border_width_top = 2
	normal.border_width_bottom = 3
	normal.border_color = Color(minf(1.0, accent.r * 1.15), minf(1.0, accent.g * 1.15), minf(1.0, accent.b * 1.15), 0.78)
	normal.corner_radius_top_left = radius
	normal.corner_radius_top_right = radius
	normal.corner_radius_bottom_left = radius
	normal.corner_radius_bottom_right = radius
	normal.content_margin_left = 18
	normal.content_margin_right = 18
	normal.content_margin_top = 10
	normal.content_margin_bottom = 10
	normal.shadow_size = 6
	normal.shadow_color = Color(accent.r * 0.4, accent.g * 0.4, accent.b * 0.4, 0.28)
	normal.shadow_offset = Vector2(0, 3)

	var hover := normal.duplicate()
	hover.bg_color = Color(accent.r * 0.58, accent.g * 0.58, accent.b * 0.58, 0.98)
	hover.border_color = Color(minf(1.0, accent.r * 1.35), minf(1.0, accent.g * 1.35), minf(1.0, accent.b * 1.35), 0.98)
	hover.shadow_size = 10
	hover.shadow_color = Color(accent.r, accent.g, accent.b, 0.42)

	var pressed := normal.duplicate()
	pressed.bg_color = Color(accent.r * 0.28, accent.g * 0.28, accent.b * 0.28, 0.95)
	pressed.border_width_bottom = 2
	pressed.shadow_size = 2

	var disabled := normal.duplicate()
	disabled.bg_color = Color(0.11, 0.13, 0.18, 0.72)
	disabled.border_color = Color(0.24, 0.28, 0.36, 0.45)
	disabled.shadow_size = 0

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("disabled", disabled)

	if with_hover_scale:
		btn.mouse_entered.connect(func():
			if btn.disabled:
				return
			btn.pivot_offset = btn.size * 0.5
			btn.create_tween().tween_property(btn, "scale", Vector2(1.03, 1.03), 0.08)
		)
		btn.mouse_exited.connect(func():
			btn.pivot_offset = btn.size * 0.5
			btn.create_tween().tween_property(btn, "scale", Vector2.ONE, 0.08)
		)


static func style_chip(btn: Button, selected: bool, accent: Color = ACCENT_GOLD) -> void:
	btn.add_theme_font_size_override("font_size", 13)
	var s := StyleBoxFlat.new()
	s.corner_radius_top_left = 8
	s.corner_radius_top_right = 8
	s.corner_radius_bottom_left = 8
	s.corner_radius_bottom_right = 8
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 5
	s.content_margin_bottom = 5
	if selected:
		s.bg_color = Color(accent.r * 0.35, accent.g * 0.35, accent.b * 0.35, 0.95)
		s.border_width_left = 2
		s.border_width_right = 2
		s.border_width_top = 2
		s.border_width_bottom = 2
		s.border_color = Color(accent.r, accent.g, accent.b, 0.95)
		s.shadow_size = 5
		s.shadow_color = Color(accent.r, accent.g, accent.b, 0.35)
		btn.add_theme_color_override("font_color", Color(1.0, 0.97, 0.85))
	else:
		s.bg_color = Color(0.11, 0.14, 0.22, 0.85)
		s.border_width_left = 1
		s.border_width_right = 1
		s.border_width_top = 1
		s.border_width_bottom = 1
		s.border_color = Color(0.28, 0.36, 0.52, 0.55)
		btn.add_theme_color_override("font_color", Color(0.75, 0.82, 0.92))

	var hover := s.duplicate()
	hover.bg_color = s.bg_color.lightened(0.12)
	hover.border_color = Color(accent.r, accent.g, accent.b, 0.85)
	var disabled := s.duplicate()
	disabled.bg_color = Color(0.08, 0.09, 0.13, 0.65)
	disabled.border_color = Color(0.20, 0.22, 0.28, 0.4)
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.48, 0.55))

	btn.add_theme_stylebox_override("normal", s)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("disabled", disabled)


static func style_label_shadow(lbl: Label, size: int = -1, color: Color = Color.WHITE) -> void:
	if size > 0:
		lbl.add_theme_font_size_override("font_size", size)
	lbl.modulate = color
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.78))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 2)


static func get_safe_margins(viewport: Viewport) -> Dictionary:
	"""换算移动端挖孔屏/刘海屏 Safe Area 到逻辑画布边距（桌面端返回全 0）"""
	var res := {"left": 0.0, "right": 0.0, "top": 0.0, "bottom": 0.0}
	if not (OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")):
		return res
	if not viewport:
		return res
	var screen_sz := Vector2(DisplayServer.screen_get_size())
	if screen_sz.x <= 0.0 or screen_sz.y <= 0.0:
		return res
	var safe := DisplayServer.get_display_safe_area()
	var vp_sz := viewport.get_visible_rect().size
	var sx := vp_sz.x / screen_sz.x
	var sy := vp_sz.y / screen_sz.y
	res["left"] = maxf(0.0, float(safe.position.x) * sx)
	res["top"] = maxf(0.0, float(safe.position.y) * sy)
	res["right"] = maxf(0.0, (screen_sz.x - float(safe.end.x)) * sx)
	res["bottom"] = maxf(0.0, (screen_sz.y - float(safe.end.y)) * sy)
	return res


static func attach_starfield(parent: Control, star_count: int = 75) -> Control:
	var sf := StarfieldControl.new()
	sf.star_count = star_count
	sf.set_anchors_preset(Control.PRESET_FULL_RECT)
	sf.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(sf)
	return sf


class StarfieldControl extends Control:
	var star_count: int = 75
	var _stars: Array[Dictionary] = []
	var _t: float = 0.0

	func _ready() -> void:
		var r := RandomNumberGenerator.new()
		r.seed = 20261230
		for _i in range(star_count):
			var tint_pick := r.randf()
			var col := Color(0.85, 0.92, 1.0)
			if tint_pick < 0.2:
				col = Color(1.0, 0.88, 0.55)  # 星金
			elif tint_pick < 0.45:
				col = Color(0.55, 0.78, 1.0)  # 星蓝
			elif tint_pick < 0.60:
				col = Color(0.82, 0.62, 1.0)  # 星紫
			_stars.append({
				"rx": r.randf(),
				"ry": r.randf(),
				"size": r.randf_range(1.1, 2.8),
				"speed": r.randf_range(0.004, 0.016),
				"phase": r.randf() * TAU,
				"twinkle": r.randf_range(1.4, 3.6),
				"col": col,
			})

	func _process(delta: float) -> void:
		_t += delta
		for s in _stars:
			s["ry"] = fposmod(float(s["ry"]) + float(s["speed"]) * delta, 1.0)
		queue_redraw()

	func _draw() -> void:
		var sz := size
		if sz.x <= 1.0 or sz.y <= 1.0:
			return
		# 深空底色
		draw_rect(Rect2(Vector2.ZERO, sz), BG_DEEP, true)
		# 柔和星云光斑
		draw_circle(Vector2(sz.x * 0.22, sz.y * 0.26), sz.y * 0.42, Color(0.10, 0.22, 0.46, 0.14))
		draw_circle(Vector2(sz.x * 0.78, sz.y * 0.72), sz.y * 0.45, Color(0.28, 0.12, 0.42, 0.13))
		draw_circle(Vector2(sz.x * 0.55, sz.y * 0.18), sz.y * 0.30, Color(0.18, 0.32, 0.52, 0.08))
		# 闪烁星屑
		for s in _stars:
			var px := float(s["rx"]) * sz.x
			var py := float(s["ry"]) * sz.y
			var a := 0.30 + 0.65 * (0.5 + 0.5 * sin(_t * float(s["twinkle"]) + float(s["phase"])))
			var c: Color = s["col"]
			var radius := float(s["size"])
			draw_circle(Vector2(px, py), radius, Color(c.r, c.g, c.b, a))
			if radius > 2.2:
				draw_circle(Vector2(px, py), radius * 2.4, Color(c.r, c.g, c.b, a * 0.16))
