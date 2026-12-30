# MetaShop - 星尘商店（深空星尘统一视觉版）
# 花费金币购买永久属性加成
extends Control

var _upgrade_rows: Array[Dictionary] = []
var _gold_label: Label


func _ready() -> void:
	_create_ui()


func _create_ui() -> void:
	UITheme.attach_starfield(self, 60)

	# 顶部栏
	var header = VBoxContainer.new()
	header.set_anchors_preset(Control.PRESET_TOP_WIDE)
	header.offset_top = 20
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 8)
	add_child(header)

	var title = Label.new()
	title.text = "🛒 星尘商店"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITheme.style_label_shadow(title, 34, Color(1.0, 0.92, 0.62))
	header.add_child(title)

	var gold_pill = PanelContainer.new()
	gold_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	gold_pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(
		Color(0.10, 0.12, 0.20, 0.90), Color(0.95, 0.76, 0.25, 0.70), 14, 20, 6
	))
	header.add_child(gold_pill)

	_gold_label = Label.new()
	_gold_label.name = "GoldLabel"
	_gold_label.text = "💰 持有金币：%d" % int(SaveSystem.data.get("total_gold", 0))
	UITheme.style_label_shadow(_gold_label, 18, Color(1.0, 0.88, 0.35))
	gold_pill.add_child(_gold_label)

	# 中部升级卡片列表
	var scroll = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_top = 122
	scroll.offset_bottom = -78
	scroll.offset_left = 120
	scroll.offset_right = -120
	add_child(scroll)

	var vbox = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	scroll.add_child(vbox)

	var upgrades = [
		{"id": "hp", "name": "❤️ 生命强化", "desc": "每级永久最大生命 +5"},
		{"id": "damage", "name": "⚔️ 伤害强化", "desc": "每级永久全伤害 +3%"},
		{"id": "speed", "name": "👟 速度强化", "desc": "每级永久移动速度 +2%"},
		{"id": "magnet", "name": "🧲 磁铁强化", "desc": "每级永久拾取范围 +5%"},
		{"id": "exp", "name": "💎 经验强化", "desc": "每级永久经验获取 +3%"},
		{"id": "armor", "name": "🛡️ 护甲强化", "desc": "每级永久护甲减伤 +1"},
	]

	for u in upgrades:
		vbox.add_child(_make_upgrade_row(u["id"], u["name"], u["desc"]))

	# 底部返回按钮
	var back_btn = Button.new()
	back_btn.text = "← 返回主菜单"
	back_btn.custom_minimum_size = Vector2(220, 46)
	UITheme.style_button(back_btn, UITheme.ACCENT_SLATE, 16, 12, true)
	back_btn.anchor_left = 0.5
	back_btn.anchor_top = 1.0
	back_btn.anchor_right = 0.5
	back_btn.anchor_bottom = 1.0
	back_btn.offset_left = -110
	back_btn.offset_right = 110
	back_btn.offset_bottom = -16
	back_btn.offset_top = -62
	add_child(back_btn)
	back_btn.pressed.connect(func():
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").play_sfx_ui_click()
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
	)


func _make_upgrade_row(upgrade_id: String, name_txt: String, desc: String) -> Control:
	var card = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UITheme.make_card_style(
		Color(0.08, 0.11, 0.20, 0.90), Color(0.32, 0.48, 0.78, 0.55), 12, 18, 12, 6
	))

	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)

	var info_col = VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_col.add_theme_constant_override("separation", 2)
	row.add_child(info_col)

	var lbl = Label.new()
	UITheme.style_label_shadow(lbl, 17, Color(0.95, 0.97, 1.0))
	info_col.add_child(lbl)

	var desc_lbl = Label.new()
	desc_lbl.text = desc
	UITheme.style_label_shadow(desc_lbl, 13, Color(0.62, 0.74, 0.88))
	info_col.add_child(desc_lbl)

	var cost_lbl = Label.new()
	UITheme.style_label_shadow(cost_lbl, 16, Color(1.0, 0.88, 0.35))
	cost_lbl.custom_minimum_size = Vector2(96, 0)
	cost_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(cost_lbl)

	var buy_btn = Button.new()
	buy_btn.custom_minimum_size = Vector2(104, 38)
	UITheme.style_button(buy_btn, UITheme.ACCENT_GOLD, 15, 10, true)
	row.add_child(buy_btn)

	var item := {"id": upgrade_id, "name": name_txt, "lbl": lbl, "cost_lbl": cost_lbl, "btn": buy_btn}
	_upgrade_rows.append(item)
	_refresh_row(item)

	buy_btn.pressed.connect(func():
		if SaveSystem.buy_upgrade(upgrade_id):
			if has_node("/root/AudioManager"):
				get_node("/root/AudioManager").play_sfx_levelup()
			_gold_label.text = "💰 持有金币：%d" % int(SaveSystem.data.get("total_gold", 0))
			for it in _upgrade_rows:
				_refresh_row(it)
	)

	return card


func _refresh_row(it: Dictionary) -> void:
	var lv: int = SaveSystem.get_upgrade_level(it["id"])
	var cost: int = SaveSystem.get_upgrade_cost(it["id"])
	var gold: int = int(SaveSystem.data.get("total_gold", 0))
	it["lbl"].text = "%s   Lv.%d" % [it["name"], lv]
	if cost < 0:
		it["cost_lbl"].text = "MAX"
		it["btn"].text = "已满级"
		it["btn"].disabled = true
	else:
		it["cost_lbl"].text = "%d 💰" % cost
		it["btn"].text = "升级"
		it["btn"].disabled = (gold < cost)
