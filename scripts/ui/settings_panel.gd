# SettingsPanel - 设置菜单
extends Control


func _ready() -> void:
	_create_ui()


func _s(key: String, fallback = null):
	var v = SaveSystem.get_setting(key)
	return v if v != null else fallback


func _create_ui() -> void:
	UITheme.attach_starfield(self, 55)

	var title = Label.new()
	title.text = "⚙️ 游戏设置"
	UITheme.style_label_shadow(title, 34, Color(0.95, 0.97, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 24
	add_child(title)

	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.offset_top = 76
	center.offset_bottom = -20
	add_child(center)

	var card = PanelContainer.new()
	card.custom_minimum_size = Vector2(520, 0)
	card.add_theme_stylebox_override("panel", UITheme.make_card_style(
		Color(0.08, 0.11, 0.19, 0.92), Color(0.34, 0.52, 0.84, 0.65), 16, 26, 20, 12
	))
	center.add_child(card)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	# 主音量滑块
	var vol = _add_slider_row(vbox, "🔊 主音量", "master_volume", 0.0, 1.0)
	vol.value_changed.connect(func(v):
		AudioManager.set_master_volume(v)
		SaveSystem.set_setting("master_volume", v)
	)

	# BGM 音量滑块
	var bgm_vol = _add_slider_row(vbox, "🎵 BGM音量", "bgm_volume", 0.0, 1.0)
	bgm_vol.value_changed.connect(func(v):
		AudioManager.set_bgm_volume(v)
		SaveSystem.set_setting("bgm_volume", v)
	)

	# SFX 音效滑块
	var sfx_vol = _add_slider_row(vbox, "💥 SFX音效", "sfx_volume", 0.0, 1.0)
	sfx_vol.value_changed.connect(func(v):
		AudioManager.set_sfx_volume(v)
		SaveSystem.set_setting("sfx_volume", v)
	)

	# UI 音效滑块
	var ui_vol = _add_slider_row(vbox, "🔔 UI音效", "ui_volume", 0.0, 1.0)
	ui_vol.value_changed.connect(func(v):
		AudioManager.set_ui_volume(v)
		SaveSystem.set_setting("ui_volume", v)
	)

	# 屏幕震动
	_add_toggle_row(vbox, "📳 屏幕震动", "screen_shake")

	# 粒子特效
	_add_toggle_row(vbox, "✨ 粒子特效", "particles")

	# 伤害数字
	_add_toggle_row(vbox, "🔢 伤害数字", "damage_numbers")

	# 全屏（仅桌面端显示）
	if not (OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")):
		var fs = _add_toggle_row(vbox, "🖥️ 全屏", "fullscreen")
		fs.toggled.connect(func(b):
			SaveSystem.set_setting("fullscreen", b)
			if b:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			else:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		)

	var spacer = Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	vbox.add_child(spacer)

	var back_btn = Button.new()
	back_btn.text = "← 返回主菜单"
	back_btn.custom_minimum_size = Vector2(220, 46)
	back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UITheme.style_button(back_btn, UITheme.ACCENT_SLATE, 16, 12, true)
	vbox.add_child(back_btn)
	back_btn.pressed.connect(func():
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").play_sfx_ui_click()
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
	)

	# 初始化音量：统一由 AudioManager 从存档应用
	AudioManager.apply_saved_volumes()


func _add_slider_row(parent: Control, label_text: String, key: String, min_v: float, max_v: float) -> HSlider:
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)

	var lbl = Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(150, 0)
	lbl.add_theme_font_size_override("font_size", 16)
	row.add_child(lbl)

	var slider = HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = 0.05
	slider.custom_minimum_size = Vector2(200, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)

	var val_lbl = Label.new()
	val_lbl.custom_minimum_size = Vector2(50, 0)
	val_lbl.add_theme_font_size_override("font_size", 14)
	row.add_child(val_lbl)
	slider.value_changed.connect(func(v): val_lbl.text = "%d%%" % int(v * 100))
	slider.value = _s(key, 0.8 if key == "master_volume" else 1.0)
	val_lbl.text = "%d%%" % int(slider.value * 100)

	return slider


func _add_toggle_row(parent: Control, label_text: String, key: String) -> CheckButton:
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)

	var lbl = Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(150, 0)
	lbl.add_theme_font_size_override("font_size", 16)
	row.add_child(lbl)

	var toggle = CheckButton.new()
	toggle.button_pressed = bool(_s(key, true))
	toggle.toggled.connect(func(b): SaveSystem.set_setting(key, b))
	row.add_child(toggle)

	return toggle
