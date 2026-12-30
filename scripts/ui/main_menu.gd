# MainMenu - 主菜单（星尘深空双栏商业化视觉版）
extends Control

var gt: Tween = null  # 标题光效循环 tween
var _diff_btns: Dictionary = {}
var _map_btns: Dictionary = {}
var _char_btns: Dictionary = {}
var _skin_btns: Dictionary = {}
var _diff_label: Label
var _map_label: Label
var _map_desc: Label
var _char_label: Label
var _passive_desc: Label
var _skin_label: Label


func _ready() -> void:
	_create_ui()
	if has_node("/root/AudioManager"):
		var am = get_node("/root/AudioManager")
		am.set_bgm_ducked(false)
		am.play_bgm_track("menu")


func _create_ui() -> void:
	# 动态深空星屑背景
	UITheme.attach_starfield(self, 85)

	# 顶部栏：标题 + 右上角生涯战绩胶囊（兼容全面屏安全区）
	var sm := UITheme.get_safe_margins(get_viewport())
	var header = MarginContainer.new()
	header.set_anchors_preset(Control.PRESET_TOP_WIDE)
	header.add_theme_constant_override("margin_left", int(28.0 + float(sm["left"])))
	header.add_theme_constant_override("margin_right", int(28.0 + float(sm["right"])))
	header.add_theme_constant_override("margin_top", int(20.0 + float(sm["top"])))
	add_child(header)

	var header_box = HBoxContainer.new()
	header.add_child(header_box)

	var title_col = VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 2)
	header_box.add_child(title_col)

	var title = Label.new()
	title.text = "✦ 星屑割草"
	UITheme.style_label_shadow(title, 42, Color(0.96, 0.98, 1.0))
	title_col.add_child(title)

	gt = create_tween().set_loops()
	gt.tween_property(title, "modulate", Color(0.84, 0.93, 1.0), 1.6).set_trans(Tween.TRANS_SINE)
	gt.tween_property(title, "modulate", Color(1.0, 0.96, 0.86), 1.6).set_trans(Tween.TRANS_SINE)

	var subtitle = Label.new()
	subtitle.text = "STARFALL SURVIVOR  ·  2D 星际割草 Roguelike"
	UITheme.style_label_shadow(subtitle, 13, Color(0.55, 0.72, 0.95))
	title_col.add_child(subtitle)

	# 顶部右侧生涯胶囊
	var s = SaveSystem.data
	var stats_pill = PanelContainer.new()
	stats_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stats_pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(
		Color(0.08, 0.11, 0.20, 0.86), Color(0.95, 0.76, 0.26, 0.55), 14, 16, 10
	))
	header_box.add_child(stats_pill)

	var stats_row = HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 18)
	stats_pill.add_child(stats_row)

	var gold_lbl = Label.new()
	gold_lbl.text = "💰 %d" % int(s.get("total_gold", 0))
	UITheme.style_label_shadow(gold_lbl, 16, Color(1.0, 0.88, 0.35))
	stats_row.add_child(gold_lbl)

	var surv_lbl = Label.new()
	var best_s := int(s.get("highest_survival", 0))
	surv_lbl.text = "⏱ 最长 %02d:%02d" % [best_s / 60, best_s % 60]
	UITheme.style_label_shadow(surv_lbl, 14, Color(0.76, 0.86, 0.98))
	stats_row.add_child(surv_lbl)

	var games_lbl = Label.new()
	games_lbl.text = "🎮 %d 局" % int(s.get("total_games", 0))
	UITheme.style_label_shadow(games_lbl, 14, Color(0.72, 0.82, 0.94))
	stats_row.add_child(games_lbl)

	# 主内容区：自适应左右双栏（适配全面屏手机与 16:9 桌面）
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.offset_top = 104
	center.offset_bottom = -20
	add_child(center)

	var main_hbox = HBoxContainer.new()
	main_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	main_hbox.add_theme_constant_override("separation", 28)
	center.add_child(main_hbox)

	# ─── 左栏：主战入口 + 2×2 功能快捷网格 ───
	var left_col = VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(360, 0)
	left_col.alignment = BoxContainer.ALIGNMENT_CENTER
	left_col.add_theme_constant_override("separation", 12)
	main_hbox.add_child(left_col)

	var level_btn = _make_cta_button("🏰  关卡模式  ·  挑战暗影领主", UITheme.ACCENT_BLUE, 64, 20)
	level_btn.pressed.connect(func(): _start_game("level"))
	left_col.add_child(level_btn)

	var inf_btn = _make_cta_button("♾️  无尽模式  ·  极限割草冲榜", UITheme.ACCENT_PURPLE, 58, 18)
	inf_btn.pressed.connect(func(): _start_game("infinite"))
	left_col.add_child(inf_btn)

	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 6)
	left_col.add_child(sp)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	left_col.add_child(grid)

	var shop_btn = _make_cta_button("🛒 星尘商店", UITheme.ACCENT_GOLD, 52, 16)
	shop_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_btn.pressed.connect(_on_shop)
	grid.add_child(shop_btn)

	var codex_btn = _make_cta_button("📖 图鉴配方", UITheme.ACCENT_CYAN, 52, 16)
	codex_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	codex_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/ui/codex.tscn"))
	grid.add_child(codex_btn)

	var settings_btn = _make_cta_button("⚙️ 游戏设置", UITheme.ACCENT_SLATE, 50, 16)
	settings_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/ui/settings.tscn"))
	grid.add_child(settings_btn)

	var quit_btn = _make_cta_button("🚪 退出游戏", UITheme.ACCENT_RED, 50, 16)
	quit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit_btn.pressed.connect(_on_quit)
	grid.add_child(quit_btn)

	# ─── 右栏：星尘磨砂出战配置卡片 ───
	var config_card = PanelContainer.new()
	config_card.custom_minimum_size = Vector2(540, 0)
	config_card.add_theme_stylebox_override("panel", UITheme.make_card_style(
		Color(0.07, 0.10, 0.18, 0.90), Color(0.32, 0.52, 0.86, 0.70), 16, 20, 16, 14
	))
	main_hbox.add_child(config_card)

	var settings_box = VBoxContainer.new()
	settings_box.alignment = BoxContainer.ALIGNMENT_CENTER
	settings_box.add_theme_constant_override("separation", 10)
	config_card.add_child(settings_box)

	var cfg_title = Label.new()
	cfg_title.text = "✦ 出战配置 ✦"
	UITheme.style_label_shadow(cfg_title, 17, Color(0.86, 0.93, 1.0))
	cfg_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_box.add_child(cfg_title)

	_build_difficulty(settings_box)
	_build_map(settings_box)
	_build_character(settings_box)
	_build_skin(settings_box)
	_build_seed(settings_box)


func _build_difficulty(box: VBoxContainer) -> void:
	_diff_label = Label.new()
	_diff_label.text = "难度：" + _get_diff_name()
	UITheme.style_label_shadow(_diff_label, 13, Color(0.68, 0.78, 0.92))
	box.add_child(_diff_label)

	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	var diff_list = [
		{"id": "easy", "text": "🌱 简单"},
		{"id": "normal", "text": "⚔️ 普通"},
		{"id": "hard", "text": "💀 困难"},
		{"id": "nightmare", "text": "🔥 噩梦"},
		{"id": "starfall", "text": "⭐ 星落"},
	]
	_diff_btns.clear()
	for d in diff_list:
		var btn = Button.new()
		btn.text = d["text"]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 34)
		var did: String = d["id"]
		btn.pressed.connect(func():
			GameState.current_difficulty = did
			_play_click()
			_refresh_diff_btns()
		)
		row.add_child(btn)
		_diff_btns[did] = btn
	_refresh_diff_btns()


func _refresh_diff_btns() -> void:
	_diff_label.text = "难度：" + _get_diff_name()
	for did in _diff_btns:
		UITheme.style_chip(_diff_btns[did], GameState.current_difficulty == did, UITheme.ACCENT_GOLD)


func _build_map(box: VBoxContainer) -> void:
	_map_label = Label.new()
	_map_label.text = "地图：" + _get_map_name()
	UITheme.style_label_shadow(_map_label, 13, Color(0.68, 0.78, 0.92))
	box.add_child(_map_label)

	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	_map_btns.clear()
	for map_id in GameState.MAPS:
		var cfg = GameState.MAPS[map_id]
		var btn = Button.new()
		btn.text = cfg["name"]
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 34)
		var mid: String = map_id
		btn.pressed.connect(func():
			GameState.current_map = mid
			_play_click()
			_refresh_map_btns()
		)
		row.add_child(btn)
		_map_btns[mid] = btn

	var map_desc_panel = PanelContainer.new()
	map_desc_panel.add_theme_stylebox_override("panel", UITheme.make_pill_style(
		Color(0.06, 0.10, 0.18, 0.72), Color(0.32, 0.56, 0.88, 0.32), 8, 10, 5
	))
	box.add_child(map_desc_panel)

	_map_desc = Label.new()
	_map_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_map_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITheme.style_label_shadow(_map_desc, 11, Color(0.74, 0.88, 1.0))
	map_desc_panel.add_child(_map_desc)

	_refresh_map_btns()


func _refresh_map_btns() -> void:
	_map_label.text = "地图：" + _get_map_name()
	if _map_desc:
		var cfg = GameState.MAPS.get(GameState.current_map, {})
		_map_desc.text = str(cfg.get("desc", ""))
	for mid in _map_btns:
		UITheme.style_chip(_map_btns[mid], GameState.current_map == mid, UITheme.ACCENT_BLUE)


func _build_character(box: VBoxContainer) -> void:
	_char_label = Label.new()
	_char_label.text = "角色：" + _get_char_name()
	UITheme.style_label_shadow(_char_label, 13, Color(0.68, 0.78, 0.92))
	box.add_child(_char_label)

	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	var unlocked_chars = SaveSystem.data.get("unlocked_characters", ["mage"])
	var char_list = [
		{"id": "mage", "text": "🧙 法师", "hint": "初始可用"},
		{"id": "argo", "text": "⚔️ 剑圣", "hint": "击杀BOSS解锁"},
		{"id": "selene", "text": "🏹 弓手", "hint": "累计杀1万只解锁"},
		{"id": "little_fried_egg", "text": "🍳 小煎蛋", "hint": "累计5局解锁"},
	]
	_char_btns.clear()
	for c in char_list:
		var cbtn = Button.new()
		var cid: String = c["id"]
		var is_unlocked: bool = cid in unlocked_chars
		cbtn.text = c["text"] if is_unlocked else c["text"] + "🔒"
		cbtn.disabled = not is_unlocked
		cbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cbtn.custom_minimum_size = Vector2(0, 36)
		cbtn.tooltip_text = c["hint"] if not is_unlocked else ""
		if is_unlocked:
			cbtn.pressed.connect(func():
				GameState.current_character = cid
				_play_click()
				_refresh_char_btns()
			)
		row.add_child(cbtn)
		_char_btns[cid] = cbtn

	# 被动描述胶囊（左侧 2.5D 角色立绘预览 + 右侧专属被动）
	var passive_panel = PanelContainer.new()
	passive_panel.add_theme_stylebox_override("panel", UITheme.make_pill_style(
		Color(0.06, 0.11, 0.22, 0.75), Color(0.32, 0.62, 0.96, 0.35), 8, 10, 6
	))
	box.add_child(passive_panel)

	var preview_row := HBoxContainer.new()
	preview_row.add_theme_constant_override("separation", 10)
	preview_row.alignment = BoxContainer.ALIGNMENT_CENTER
	passive_panel.add_child(preview_row)

	var preview_tex := TextureRect.new()
	preview_tex.name = "HeroPreview"
	preview_tex.custom_minimum_size = Vector2(54, 54)
	preview_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview_row.add_child(preview_tex)
	set_meta("char_preview", preview_tex)

	_passive_desc = Label.new()
	_passive_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_passive_desc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_passive_desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_label_shadow(_passive_desc, 12, Color(0.55, 0.84, 1.0))
	preview_row.add_child(_passive_desc)

	_refresh_char_btns()


func _refresh_char_btns() -> void:
	_char_label.text = "角色：" + _get_char_name()
	_passive_desc.text = _get_char_passive()
	for cid in _char_btns:
		UITheme.style_chip(_char_btns[cid], GameState.current_character == cid, UITheme.ACCENT_CYAN)
	if has_meta("char_preview"):
		var preview: TextureRect = get_meta("char_preview")
		if is_instance_valid(preview):
			var tex_path: String = Player.HERO_TEXTURES.get(GameState.current_character, Player.HERO_TEXTURES["mage"])
			preview.texture = load(tex_path)
			var sk = GameState.SKINS.get(GameState.selected_skin, GameState.SKINS["default"])
			preview.modulate = sk["color"]


func _build_skin(box: VBoxContainer) -> void:
	_skin_label = Label.new()
	_skin_label.text = "皮肤：" + _get_skin_name()
	UITheme.style_label_shadow(_skin_label, 13, Color(0.68, 0.78, 0.92))
	box.add_child(_skin_label)

	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	box.add_child(row)
	_skin_btns.clear()
	for sid in GameState.SKINS:
		var sbtn = Button.new()
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbtn.custom_minimum_size = Vector2(0, 32)
		sbtn.add_theme_font_size_override("font_size", 12)
		row.add_child(sbtn)
		_skin_btns[sid] = sbtn
		var id: String = sid
		sbtn.pressed.connect(func():
			if id in SaveSystem.data["unlocked_skins"]:
				SaveSystem.select_skin(id)
				_play_click()
			elif SaveSystem.buy_skin(id):
				if has_node("/root/AudioManager"):
					get_node("/root/AudioManager").play_sfx_levelup()
			_refresh_skin_btns()
		)
	_refresh_skin_btns()


func _refresh_skin_btns() -> void:
	_skin_label.text = "皮肤：" + _get_skin_name()
	if has_meta("char_preview"):
		var preview: TextureRect = get_meta("char_preview")
		if is_instance_valid(preview):
			var sk_cur = GameState.SKINS.get(GameState.selected_skin, GameState.SKINS["default"])
			preview.modulate = sk_cur["color"]
	var unlocked = SaveSystem.data.get("unlocked_skins", ["default"])
	for sid in _skin_btns:
		var sk = GameState.SKINS[sid]
		var sbtn: Button = _skin_btns[sid]
		var is_unlocked: bool = sid in unlocked
		var is_sel: bool = (sid == GameState.selected_skin)
		if not is_unlocked:
			sbtn.text = "%s🔒%d" % [sk["name"], int(sk["price"])]
		elif is_sel:
			sbtn.text = "✓ " + str(sk["name"])
		else:
			sbtn.text = str(sk["name"])
		var bg_col: Color = sk["color"]
		var st := StyleBoxFlat.new()
		st.bg_color = Color(clampf(bg_col.r * 0.72, 0.0, 1.0), clampf(bg_col.g * 0.72, 0.0, 1.0), clampf(bg_col.b * 0.72, 0.0, 1.0), 0.92)
		st.border_width_left = 2 if is_sel else 1
		st.border_width_right = 2 if is_sel else 1
		st.border_width_top = 2 if is_sel else 1
		st.border_width_bottom = 2 if is_sel else 1
		st.border_color = Color(1.0, 0.92, 0.45, 1.0) if is_sel else Color(1, 1, 1, 0.25)
		st.corner_radius_top_left = 8
		st.corner_radius_top_right = 8
		st.corner_radius_bottom_left = 8
		st.corner_radius_bottom_right = 8
		sbtn.add_theme_stylebox_override("normal", st)
		var hov := st.duplicate()
		hov.bg_color = st.bg_color.lightened(0.15)
		sbtn.add_theme_stylebox_override("hover", hov)
		sbtn.add_theme_stylebox_override("pressed", hov)
		var lum := 0.299 * st.bg_color.r + 0.587 * st.bg_color.g + 0.114 * st.bg_color.b
		var txt_col := Color(0.08, 0.08, 0.12) if lum > 0.55 else Color.WHITE
		sbtn.add_theme_color_override("font_color", txt_col)
		sbtn.add_theme_color_override("font_hover_color", txt_col)


func _build_seed(box: VBoxContainer) -> void:
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	var lbl = Label.new()
	lbl.text = "🌱 随机种子"
	UITheme.style_label_shadow(lbl, 12, Color(0.62, 0.72, 0.85))
	row.add_child(lbl)

	var seed_input = LineEdit.new()
	seed_input.placeholder_text = "留空随机生成（输入相同种子可复刻地图与掉率）"
	seed_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_input.custom_minimum_size = Vector2(0, 32)
	seed_input.add_theme_font_size_override("font_size", 12)
	seed_input.add_theme_stylebox_override("normal", UITheme.make_pill_style(
		Color(0.05, 0.07, 0.13, 0.9), Color(0.28, 0.40, 0.62, 0.55), 8, 10, 4
	))
	seed_input.text = GameState.game_seed
	seed_input.text_changed.connect(func(t): GameState.game_seed = t)
	row.add_child(seed_input)


func _make_cta_button(text: String, color: Color, height: int = 54, font_size: int = 18) -> Button:
	var btn = Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0, height)
	UITheme.style_button(btn, color, font_size, 12, true)
	btn.pressed.connect(_play_click)
	return btn


func _play_click() -> void:
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sfx_ui_click()


func _start_game(mode: String = "level") -> void:
	if gt:
		gt.kill()
	gt = null
	GameState.current_mode = mode
	SaveSystem.apply_meta_to_gamestate()
	get_tree().change_scene_to_file("res://scenes/levels/main.tscn")


func _on_shop() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/meta_shop.tscn")


func _on_quit() -> void:
	get_tree().quit()


func _get_diff_name() -> String:
	match GameState.current_difficulty:
		"easy": return "🌱 简单"
		"hard": return "💀 困难"
		"nightmare": return "🔥 噩梦"
		"starfall": return "⭐ 星落"
		_: return "⚔️ 普通"


func _get_map_name() -> String:
	var cfg = GameState.MAPS.get(GameState.current_map, {})
	return cfg.get("name", GameState.current_map)


func _get_char_name() -> String:
	match GameState.current_character:
		"argo": return "⚔️ 剑圣"
		"selene": return "🏹 弓手"
		"little_fried_egg": return "🍳 小煎蛋"
		_: return "🧙 法师"


func _get_char_passive() -> String:
	match GameState.current_character:
		"argo": return "⚔️ 剑气纵横：近战击杀 10% 触发 360° 剑气"
		"selene": return "🎯 鹰眼：射程 +25%，暴击率 +10%"
		"little_fried_egg": return "🌋 炽热之心：灼烧持续时间翻倍"
		_: return "⭐ 星尘共鸣：每 5 级武器范围 +5%"


func _get_skin_name() -> String:
	return GameState.SKINS.get(GameState.selected_skin, {}).get("name", "星蓝")
