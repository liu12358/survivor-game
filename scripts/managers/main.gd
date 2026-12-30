# Main - 主关卡控制器
# 管理游戏循环、波次、升级系统、BOSS触发
class_name Main
extends Node2D

const BOSS_SPAWN_TIME: float = 600.0  # 10分钟
const BOSS_COUNTDOWN_START: float = 30.0  # 提前30秒倒计时
const TOTAL_GAME_TIME: float = 900.0  # 15分钟通关（关卡模式）
const INFINITE_BOSS_INTERVAL: float = 300.0  # 无尽模式每5分钟刷BOSS

@onready var player: Node2D = $Player
@onready var enemy_spawner: Node2D = $EnemySpawner
@onready var camera: Camera2D = $Player/Camera2D
@onready var hud: CanvasLayer = $HUD
@onready var level_up_panel: Node = $LevelUpPanel

var _boss_spawned: bool = false
var _boss_countdown_active: bool = false
var _game_ended: bool = false
var _game_settled: bool = false   # 本局是否已结算（防止"继续无尽"后二次结算）
var _total_game_time: float = 0.0
var _next_boss_time: float = 0.0
var _star_timer: float = 0.0
var _sword_wave_active: bool = false   # 剑气纵横防递归
var _last_countdown_tick: int = -1     # BOSS 倒计时去重，避免同值信号刷屏

# 震屏
var _shake_amplitude: float = 0.0
var _shake_duration: float = 0.0
var _shake_priority: float = 0.0
var _camera_original_pos: Vector2
var _shake_elapsed: float = 0.0        # 当前震屏已耗时
var _shake_total_duration: float = 0.0 # 当前震屏总时长（用于线性衰减）

# Camera Breathing — 动态视场收缩
const CAMERA_ZOOM_DEFAULT: float = 1.0
const CAMERA_ZOOM_OUT_MAX: float = 0.85
const CAMERA_ZOOM_EPIC_IN: float = 1.15
const CAMERA_ZOOM_SMOOTH: float = 2.5   # 平滑速度
var _target_zoom: float = CAMERA_ZOOM_DEFAULT
var _epic_zoom_timer: float = 0.0
var _epic_zoom_active: bool = false

const GRID_SIZE: float = 96.0
var MAP_RADIUS: float = 800.0
var _map_config: Dictionary = {}

# 障碍物节点容器
var _obstacles_node: Node2D = null
var _bg_seed: int = 0
var _bg_texture: ImageTexture = null


func _ready() -> void:
	# 加载当前地图配置
	_map_config = GameState.get_current_map_config()
	MAP_RADIUS = _map_config.get("radius", 800.0)
	# Main 保持 PAUSABLE（默认），确保暂停时玩家/敌人/子弹等子节点全部冻结（B-13）。
	# ESC 暂停切换改由 PauseMenu（ALWAYS）处理。
	_setup_pools()
	_setup_joystick()
	_setup_cheat()
	_setup_glow()
	_setup_boundary()
	_setup_obstacles_container()
	_setup_tutorial()
	_setup_performance_panel()
	_setup_screenshot_manager()
	# P-2：一次性生成背景纹理缓存
	_generate_bg_texture()
	_start_game()
	# 强制重绘
	queue_redraw()


func _setup_performance_panel() -> void:
	if get_tree().get_first_node_in_group("performance_panel"):
		return
	var pp = load("res://scripts/ui/performance_panel.gd").new()
	add_child(pp)


func _setup_screenshot_manager() -> void:
	if get_tree().get_first_node_in_group("screenshot_manager"):
		return
	var sm = load("res://scripts/ui/screenshot_manager.gd").new()
	add_child(sm)


const BOUNDARY_SEGMENTS: int = 48
const BOUNDARY_WALL_THICKNESS: float = 40.0
var _obstacle_data: Array[Dictionary] = []  # [{pos: Vector2, size: Vector2, radius: float}]
static var _bg_tex_cache: Dictionary = {}   # {"map_id_radius": ImageTexture}

# 地图特色机制状态（草原星屑雨 / 地牢减速寒潭 / 水晶洞增益光柱 / 全图补给宝箱）
var _map_features_node: Node2D = null
var _slow_zones: Array[Dictionary] = []     # [{pos: Vector2, radius: float, node: Node2D}]
var _buff_pillars: Array[Dictionary] = []   # [{pos: Vector2, radius: float, node: Node2D}]
var _feature_tick: float = 0.0
var _stardust_timer: float = 15.0           # 开局 15 秒迎来首波星屑雨，之后每 35 秒一波
var _pillar_shift_timer: float = 28.0
var _crate_respawn_timer: float = 45.0


func get_obstacle_data() -> Array[Dictionary]:
	return _obstacle_data


func get_map_feature_markers() -> Array[Dictionary]:
	"""供小地图渲染地图特色区域（减速区 / 星能光柱 / 补给宝箱）"""
	var markers: Array[Dictionary] = []
	for sz in _slow_zones:
		markers.append({"type": "slow", "pos": sz["pos"], "radius": sz["radius"]})
	for bp in _buff_pillars:
		markers.append({"type": "buff", "pos": bp["pos"], "radius": bp["radius"]})
	for crate in get_tree().get_nodes_in_group("crate"):
		if is_instance_valid(crate) and crate is Node2D:
			markers.append({"type": "crate", "pos": crate.global_position, "radius": 18.0})
	return markers


func is_point_blocked(pos: Vector2, margin: float = 24.0) -> bool:
	for obs in _obstacle_data:
		var r: float = float(obs["radius"]) + margin
		if pos.distance_squared_to(obs["pos"]) < r * r:
			return true
	return false


func _setup_boundary() -> void:
	var body = StaticBody2D.new()
	body.name = "MapBoundary"
	body.collision_layer = 1 << 8  # layer 9 = boundary
	body.collision_mask = 1 | 2    # 碰撞玩家(1)和敌人(2)
	add_child(body)
	_rebuild_boundary_segments(body)


func _rebuild_boundary_segments(body: StaticBody2D) -> void:
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	var seg_arc := TAU / float(BOUNDARY_SEGMENTS)
	var seg_len := 2.0 * MAP_RADIUS * tan(seg_arc * 0.5) + 8.0
	var wall_dist := MAP_RADIUS + BOUNDARY_WALL_THICKNESS * 0.5
	for i in range(BOUNDARY_SEGMENTS):
		var ang := float(i) * seg_arc
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(BOUNDARY_WALL_THICKNESS, seg_len)
		shape.shape = rect
		shape.position = Vector2(cos(ang), sin(ang)) * wall_dist
		shape.rotation = ang
		body.add_child(shape)


func _setup_obstacles_container() -> void:
	_obstacles_node = Node2D.new()
	_obstacles_node.name = "Obstacles"
	_obstacles_node.z_index = 1  # 必须高于 Main 背景 _draw() 的 z_index=0，且低于武器(5)
	add_child(_obstacles_node)


func _generate_obstacles() -> void:
	_obstacle_data.clear()
	if not _obstacles_node:
		return
	# 清除旧障碍物
	for child in _obstacles_node.get_children():
		child.queue_free()

	var obs_count = int(_map_config.get("obstacle_count", 0))
	if obs_count <= 0:
		return

	var rng = GameState.rng
	var obs_min = float(_map_config.get("obstacle_min_size", 40.0))
	var obs_max = float(_map_config.get("obstacle_max_size", 80.0))
	var obs_color: Color = _map_config.get("obstacle_color", Color(0.2, 0.2, 0.2))
	const SPAWN_SAFE_RADIUS := 140.0
	const MIN_GAP := 36.0

	for i in range(obs_count):
		var w: float = rng.randf_range(obs_min, obs_max)
		var h: float = rng.randf_range(obs_min, obs_max)
		var bound_r: float = Vector2(w * 0.5, h * 0.5).length()
		var max_dist: float = maxf(SPAWN_SAFE_RADIUS + bound_r + 10.0, MAP_RADIUS - bound_r - 30.0)

		var chosen_pos := Vector2.ZERO
		var placed := false
		for _attempt in range(40):
			var angle: float = rng.randf() * TAU
			var dist: float = rng.randf_range(SPAWN_SAFE_RADIUS + bound_r, max_dist)
			var candidate := Vector2(cos(angle), sin(angle)) * dist
			var overlaps := false
			for existing in _obstacle_data:
				var min_d: float = bound_r + float(existing["radius"]) + MIN_GAP
				if candidate.distance_squared_to(existing["pos"]) < min_d * min_d:
					overlaps = true
					break
			if not overlaps:
				chosen_pos = candidate
				placed = true
				break

		if not placed:
			continue

		_obstacle_data.append({
			"pos": chosen_pos,
			"size": Vector2(w, h),
			"radius": bound_r,
		})

		var body = StaticBody2D.new()
		body.name = "Obstacle_%d" % i
		body.add_to_group("obstacle")
		body.collision_layer = 1 << 3  # layer 4 = obstacle
		body.collision_mask = 1 | 2 | 4  # 碰撞玩家(1)+敌人(2)+投射物(3)

		var shape = CollisionShape2D.new()
		var rect = RectangleShape2D.new()
		rect.size = Vector2(w, h)
		shape.shape = rect
		body.add_child(shape)

		# 2.5D 俯视角立体障碍物可视化（按地图区分：水晶洞发光晶柱 / 地牢2.5D石柱）
		var is_crystal := (GameState.current_map == "crystal_cave")
		if is_crystal:
			_build_crystal_obstacle_visual(body, w, h, obs_color)
		else:
			_build_dungeon_pillar_visual(body, w, h, obs_color)

		body.global_position = chosen_pos
		body.rotation = rng.randf() * TAU if is_crystal else rng.randf_range(-0.18, 0.18)
		_obstacles_node.add_child(body)


func _build_dungeon_pillar_visual(body: StaticBody2D, w: float, h: float, base_col: Color) -> void:
	"""2.5D 立体地牢石柱：右下投影 + 暗色侧壁 + 受光顶面 + 内部石刻线"""
	var shadow := ColorRect.new()
	shadow.color = Color(0.0, 0.0, 0.02, 0.48)
	shadow.size = Vector2(w + 4.0, h + 4.0)
	shadow.position = Vector2(-w * 0.5 + 5.0, -h * 0.5 + 7.0)
	shadow.z_index = 0
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(shadow)

	var side := ColorRect.new()
	side.color = base_col.darkened(0.32)
	side.size = Vector2(w, h)
	side.position = Vector2(-w * 0.5, -h * 0.5)
	side.z_index = 1
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(side)

	# 顶面略微上抬营造 2.5D 厚度
	var top_h := maxf(8.0, h - 7.0)
	var top := ColorRect.new()
	top.color = base_col.lightened(0.14)
	top.size = Vector2(w - 4.0, top_h)
	top.position = Vector2(-w * 0.5 + 2.0, -h * 0.5 + 1.0)
	top.z_index = 1
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(top)

	# 顶部与左侧受光高光边
	var hl_t := ColorRect.new()
	hl_t.color = base_col.lightened(0.38)
	hl_t.size = Vector2(w - 4.0, 3.0)
	hl_t.position = Vector2(-w * 0.5 + 2.0, -h * 0.5 + 1.0)
	hl_t.z_index = 1
	hl_t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(hl_t)

	var hl_l := ColorRect.new()
	hl_l.color = base_col.lightened(0.28)
	hl_l.size = Vector2(3.0, top_h)
	hl_l.position = Vector2(-w * 0.5 + 2.0, -h * 0.5 + 1.0)
	hl_l.z_index = 1
	hl_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(hl_l)

	# 内部石刻装饰框
	if w >= 36.0 and h >= 36.0:
		var inner := ColorRect.new()
		inner.color = base_col.darkened(0.14)
		inner.size = Vector2(w - 18.0, maxf(6.0, top_h - 14.0))
		inner.position = Vector2(-(w - 18.0) * 0.5, -h * 0.5 + 8.0)
		inner.z_index = 1
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(inner)


func _build_crystal_obstacle_visual(body: StaticBody2D, w: float, h: float, base_col: Color) -> void:
	"""水晶洞发光多面晶柱：柔光外晕 + 投影 + 六边形晶柱切面 + 高光晶棱"""
	var hw := w * 0.5
	var hh := h * 0.5

	var glow := VFX.make_glow(Color(0.32, 0.72, 1.0), maxf(w, h) * 1.75, 0.34)
	glow.z_index = 0
	body.add_child(glow)

	var pts := PackedVector2Array([
		Vector2(0.0, -hh),
		Vector2(hw * 0.92, -hh * 0.38),
		Vector2(hw * 0.85, hh * 0.45),
		Vector2(0.0, hh),
		Vector2(-hw * 0.88, hh * 0.42),
		Vector2(-hw * 0.92, -hh * 0.35),
	])

	var shadow := Polygon2D.new()
	shadow.polygon = pts
	shadow.position = Vector2(5.0, 7.0)
	shadow.color = Color(0.0, 0.02, 0.08, 0.50)
	shadow.z_index = 0
	body.add_child(shadow)

	var crystal := Polygon2D.new()
	crystal.polygon = pts
	crystal.color = Color(0.16, 0.38, 0.72, 0.96)
	crystal.z_index = 1
	body.add_child(crystal)

	# 亮面切角（左上方受光晶面）
	var facet := Polygon2D.new()
	facet.polygon = PackedVector2Array([
		Vector2(0.0, -hh),
		Vector2(hw * 0.92, -hh * 0.38),
		Vector2(0.0, 0.0),
		Vector2(-hw * 0.92, -hh * 0.35),
	])
	facet.color = Color(0.42, 0.82, 1.0, 0.78)
	facet.z_index = 1
	body.add_child(facet)

	# 中心亮白晶核高光
	var core := Polygon2D.new()
	core.polygon = PackedVector2Array([
		Vector2(0.0, -hh * 0.52),
		Vector2(hw * 0.38, 0.0),
		Vector2(0.0, hh * 0.42),
		Vector2(-hw * 0.38, 0.0),
	])
	core.color = Color(0.80, 0.97, 1.0, 0.62)
	core.z_index = 1
	body.add_child(core)

	# 晶棱描边
	var outline := Line2D.new()
	outline.points = pts
	outline.closed = true
	outline.width = 2.0
	outline.default_color = Color(0.68, 0.92, 1.0, 0.92)
	outline.z_index = 1
	body.add_child(outline)


func _setup_glow() -> void:
	# 全局辉光（让亮部 bloom）。仅 forward_plus/mobile（桌面/安卓）生效；
	# Web 的 Compatibility 渲染器会忽略，不报错——Web 靠程序化光晕(VFX)发光。
	var env := Environment.new()
	env.background_mode = Environment.BG_CANVAS
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_strength = 1.2
	env.glow_bloom = 0.15
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 0.8
	# 注意：Godot 4 已移除 Environment.glow_layers（原 Godot3 的 bitmask 属性）。
	# 改为按渲染层级分别控制的 glow_levels/1..7，这里沿用引擎默认值
	# （layer2=0.8 / layer3=0.4 / layer4=0.1，其余 0），实现"全局辉光"。
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# 屏幕暗角（CanvasLayer 确保在最上层）
	_setup_vignette()


func _setup_vignette() -> void:
	var vignette_layer := CanvasLayer.new()
	vignette_layer.layer = 10
	vignette_layer.name = "Vignette"
	add_child(vignette_layer)

	# 创建暗角纹理
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size / 2.0, size / 2.0)
	for x in range(size):
		for y in range(size):
			var d := Vector2(x - y if false else x, y).distance_to(center) / (size / 2.0)
			var alpha := clampf((d - 0.5) * 1.5, 0.0, 0.7)
			img.set_pixel(x, y, Color(0, 0, 0, alpha))

	var tex := ImageTexture.create_from_image(img)
	var sprite := TextureRect.new()
	sprite.texture = tex
	sprite.set_anchors_preset(Control.PRESET_FULL_RECT)
	sprite.stretch_mode = TextureRect.STRETCH_SCALE
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sprite.modulate = Color(0.8, 0.85, 1.0, 0.4)
	vignette_layer.add_child(sprite)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		# 刚进局 0.5 秒内忽略失焦（防止手机沉浸模式切换/系统导航栏隐藏误弹暂停）
		if _total_game_time < 0.5:
			return
		# 模态面板（升级/结算）显示中不触发自动暂停，避免叠加卡死
		if not GameState.is_paused and not _game_ended and not GameState.modal_active:
			_pause_game()


func _draw() -> void:
	# P-2：使用预生成的背景纹理（每帧只需 1 次 draw_texture）
	if _bg_texture:
		draw_texture(_bg_texture, Vector2.ZERO - _bg_texture.get_size() / 2.0)
	else:
		_draw_dungeon_background()  # 兜底

	# 主题能量结界外环 + 8 方位罗盘刻度（清晰传达地图边界与方位）
	var outer_col := Color(0.45, 0.85, 0.55, 0.88)
	var glow_col := Color(0.30, 0.72, 0.45, 0.28)
	if GameState.current_map == "dungeon":
		outer_col = Color(0.92, 0.65, 0.30, 0.90)
		glow_col = Color(0.80, 0.42, 0.18, 0.28)
	elif GameState.current_map == "crystal_cave":
		outer_col = Color(0.45, 0.78, 1.0, 0.92)
		glow_col = Color(0.55, 0.35, 1.0, 0.30)

	# 外层柔光结界带 + 亮内环 + 内警示虚线环
	draw_arc(Vector2.ZERO, MAP_RADIUS + 4.0, 0, TAU, 96, glow_col, 14.0)
	draw_arc(Vector2.ZERO, MAP_RADIUS, 0, TAU, 96, outer_col, 3.5)
	draw_arc(Vector2.ZERO, MAP_RADIUS - 14.0, 0, TAU, 96, Color(outer_col.r, outer_col.g, outer_col.b, 0.22), 1.5)

	# 中圈 50% 空间导航圆 + 8 方位短刻度
	var mid_r := MAP_RADIUS * 0.52
	draw_arc(Vector2.ZERO, mid_r, 0, TAU, 72, Color(outer_col.r, outer_col.g, outer_col.b, 0.14), 1.5)
	for i in range(8):
		var ang := float(i) * TAU / 8.0
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(dir * (MAP_RADIUS - 26.0), dir * (MAP_RADIUS - 4.0), Color(outer_col.r, outer_col.g, outer_col.b, 0.55), 2.5)
		draw_line(dir * 66.0, dir * 102.0, Color(outer_col.r, outer_col.g, outer_col.b, 0.28), 2.0)


func _draw_dungeon_background() -> void:
	# 简单的地牢背景：用draw_circle和draw_rect直接绘制
	# 1. 底色
	draw_circle(Vector2.ZERO, MAP_RADIUS, Color(0.12, 0.10, 0.14))

	# 2. 石砖网格线
	var grid_color = Color(0.18, 0.16, 0.22, 0.5)
	var tile_size = 48.0
	for i in range(-int(MAP_RADIUS / tile_size), int(MAP_RADIUS / tile_size) + 1):
		var x = i * tile_size
		var half_h = sqrt(max(0.0, MAP_RADIUS * MAP_RADIUS - x * x))
		if half_h > 0:
			draw_line(Vector2(x, -half_h), Vector2(x, half_h), grid_color, 1.0)
		var y = i * tile_size
		var half_w = sqrt(max(0.0, MAP_RADIUS * MAP_RADIUS - y * y))
		if half_w > 0:
			draw_line(Vector2(-half_w, y), Vector2(half_w, y), grid_color, 1.0)

	# 3. 砖块装饰（随机分布的小方块）
	var rng = RandomNumberGenerator.new()
	rng.seed = 42
	for k in range(40):
		var angle = rng.randf() * TAU
		var dist = rng.randf_range(50, MAP_RADIUS * 0.8)
		var pos = Vector2(cos(angle), sin(angle)) * dist
		var brick_size = rng.randf_range(20, 40)
		var rect = Rect2(pos.x - brick_size/2, pos.y - brick_size/2, brick_size, brick_size)
		var shade = rng.randf_range(0.14, 0.20)
		draw_rect(rect, Color(shade, shade * 0.9, shade * 1.1))

	# 4. 火把光点
	for j in range(15):
		var angle = rng.randf() * TAU
		var dist = rng.randf_range(100, MAP_RADIUS * 0.7)
		var pos = Vector2(cos(angle), sin(angle)) * dist
		draw_circle(pos, 12, Color(0.5, 0.3, 0.1, 0.15))
		draw_circle(pos, 4, Color(0.9, 0.6, 0.2, 0.6))

	# 5. 中心出生点
	draw_circle(Vector2.ZERO, 50, Color(0.18, 0.16, 0.22, 0.3))


# P-2：按地图缓存高质量地貌背景纹理（去除杂乱黑方块，加入专属地形肌理、晶脉/草斑/石砖与中心星盘）
func _generate_bg_texture() -> void:
	var cache_key := "v2_%s_%d" % [GameState.current_map, int(MAP_RADIUS)]
	if _bg_tex_cache.has(cache_key):
		_bg_texture = _bg_tex_cache[cache_key]
		return

	var size := int(MAP_RADIUS * 2.0 + 4.0)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center := Vector2(size / 2.0, size / 2.0)

	var bg_color: Color = _map_config.get("bg_color", Color(0.12, 0.10, 0.14))
	var grid_color: Color = _map_config.get("grid_color", Color(0.18, 0.16, 0.22, 0.5))
	var tile_size := 56.0

	# 1. 底色圆形 + 外缘柔和渐暗环（增强中心视觉聚焦）
	_fill_circle_on_img(img, center, MAP_RADIUS, bg_color.darkened(0.18))
	_fill_circle_on_img(img, center, MAP_RADIUS * 0.88, bg_color.darkened(0.08))
	_fill_circle_on_img(img, center, MAP_RADIUS * 0.72, bg_color)

	# 2. 按地图绘制专属地貌肌理（替代原先随机黑方块）
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(GameState.current_map) ^ 2026
	if GameState.current_map == "grassland":
		# 柔和草丛色块 + 暖阳花点
		for _i in range(42):
			var a := rng.randf() * TAU
			var d := rng.randf_range(70.0, MAP_RADIUS * 0.88)
			var p := center + Vector2(cos(a), sin(a)) * d
			var rad := rng.randf_range(26.0, 68.0)
			var patch_col := bg_color.lightened(0.06) if rng.randf() > 0.45 else bg_color.darkened(0.08)
			_fill_circle_on_img(img, p, rad, patch_col)
	elif GameState.current_map == "dungeon":
		# 错缝古堡石砖（柔和明暗差，不发黑）
		var bw := 56.0
		var bh := 36.0
		var rows := int(MAP_RADIUS * 2.0 / bh)
		for ry in range(-rows / 2, rows / 2 + 1):
			var y := center.y + float(ry) * bh
			var x_off := (bw * 0.5) if (ry & 1) != 0 else 0.0
			var cols := int(MAP_RADIUS * 2.0 / bw)
			for rx in range(-cols / 2, cols / 2 + 1):
				var x := center.x + float(rx) * bw + x_off
				var brick_c := Vector2(x + bw * 0.5, y + bh * 0.5)
				if brick_c.distance_to(center) > MAP_RADIUS - 28.0:
					continue
				if rng.randf() < 0.28:
					var tone := bg_color.lightened(0.05) if rng.randf() > 0.5 else bg_color.darkened(0.06)
					_fill_rect_on_img(img, Rect2(x + 2.0, y + 2.0, bw - 4.0, bh - 4.0), tone)
	else:
		# 水晶洞：深邃星夜岩层 + 12 条向外分叉的发光青紫地下晶脉
		for _i in range(30):
			var a := rng.randf() * TAU
			var d := rng.randf_range(80.0, MAP_RADIUS * 0.85)
			var p := center + Vector2(cos(a), sin(a)) * d
			_fill_circle_on_img(img, p, rng.randf_range(32.0, 74.0), Color(0.08, 0.11, 0.22, 1.0))
		var vein_col := Color(0.22, 0.52, 0.85, 0.42)
		var vein_core := Color(0.45, 0.82, 1.0, 0.55)
		for v in range(12):
			var ang := float(v) * TAU / 12.0 + rng.randf_range(-0.14, 0.14)
			var cur := center + Vector2(cos(ang), sin(ang)) * 72.0
			for _seg in range(5):
				ang += rng.randf_range(-0.32, 0.32)
				var nxt := cur + Vector2(cos(ang), sin(ang)) * rng.randf_range(85.0, 145.0)
				if nxt.distance_to(center) > MAP_RADIUS - 30.0:
					break
				_draw_line_to_img(img, cur, nxt, vein_col)
				_draw_line_to_img(img, cur + Vector2(1, 0), nxt + Vector2(1, 0), vein_core)
				cur = nxt

	# 3. 柔和网格线（提升空间速度感，低对比度不抢眼）
	var soft_grid := Color(grid_color.r, grid_color.g, grid_color.b, minf(grid_color.a, 0.32))
	var half_tiles := int(MAP_RADIUS / tile_size)
	for i in range(-half_tiles, half_tiles + 1):
		var offset := float(i) * tile_size
		var x := center.x + offset
		var half_h := sqrt(maxf(0.0, MAP_RADIUS * MAP_RADIUS - offset * offset))
		if half_h > 0.0:
			_draw_line_to_img(img, Vector2(x, center.y - half_h), Vector2(x, center.y + half_h), soft_grid)
		var y := center.y + offset
		var half_w := sqrt(maxf(0.0, MAP_RADIUS * MAP_RADIUS - offset * offset))
		if half_w > 0.0:
			_draw_line_to_img(img, Vector2(center.x - half_w, y), Vector2(center.x + half_w, y), soft_grid)

	# 4. 氛围光点（草原暖金星花 / 地牢壁炉火把 / 水晶洞冷青结晶）
	var light_color := Color(0.95, 0.85, 0.38, 0.72)
	var glow_color := Color(0.65, 0.55, 0.22, 0.16)
	if GameState.current_map == "dungeon":
		light_color = Color(1.0, 0.58, 0.22, 0.78)
		glow_color = Color(0.62, 0.30, 0.10, 0.18)
	elif GameState.current_map == "crystal_cave":
		light_color = Color(0.48, 0.88, 1.0, 0.78)
		glow_color = Color(0.24, 0.45, 0.88, 0.18)
	for j in range(18):
		var angle := float(j) * TAU / 18.0 + rng.randf_range(-0.15, 0.15)
		var dist := rng.randf_range(160.0, MAP_RADIUS * 0.82)
		var pos := center + Vector2(cos(angle), sin(angle)) * dist
		_fill_circle_on_img(img, pos, 14.0, glow_color)
		_fill_circle_on_img(img, pos, 3.5, light_color)

	# 5. 中心星辰出生法阵（清晰空间地标）
	_fill_circle_on_img(img, center, 62.0, bg_color.lightened(0.08))
	_fill_circle_on_img(img, center, 44.0, bg_color.lightened(0.14))
	_fill_circle_on_img(img, center, 16.0, Color(light_color.r, light_color.g, light_color.b, 0.28))

	_bg_texture = ImageTexture.create_from_image(img)
	_bg_tex_cache[cache_key] = _bg_texture


# 使用引擎原生 Image.fill_rect 批量填充矩形（替代 GDScript 逐像素循环）
func _fill_rect_on_img(img: Image, rect: Rect2, color: Color) -> void:
	var x0 := maxi(0, int(rect.position.x))
	var y0 := maxi(0, int(rect.position.y))
	var x1 := mini(img.get_width(), int(rect.end.x))
	var y1 := mini(img.get_height(), int(rect.end.y))
	if x1 > x0 and y1 > y0:
		img.fill_rect(Rect2i(x0, y0, x1 - x0, y1 - y0), color)


# 优化的圆形填充：每条扫描线直接调用一次原生 fill_rect（比逐像素 set_pixel 快 10x+）
func _fill_circle_on_img(img: Image, center: Vector2, radius: float, color: Color) -> void:
	var cx := int(center.x)
	var cy := int(center.y)
	var r := int(radius)
	var r_sq := radius * radius
	var w := img.get_width()
	var h := img.get_height()
	for dy in range(-r, r + 1):
		var py := cy + dy
		if py < 0 or py >= h:
			continue
		var dx_max := int(sqrt(maxf(0.0, r_sq - float(dy * dy))))
		var x0 := maxi(0, cx - dx_max)
		var x1 := mini(w, cx + dx_max + 1)
		if x1 > x0:
			img.fill_rect(Rect2i(x0, py, x1 - x0, 1), color)


func _draw_line_to_img(img: Image, from: Vector2, to: Vector2, color: Color) -> void:
	var steps = int(max(abs(to.x - from.x), abs(to.y - from.y)))
	if steps == 0:
		return
	var w = img.get_width()
	var h = img.get_height()
	for i in range(steps + 1):
		var t = float(i) / steps
		var px = int(lerpf(from.x, to.x, t))
		var py = int(lerpf(from.y, to.y, t))
		if px >= 0 and px < w and py >= 0 and py < h:
			img.set_pixel(px, py, color)


func _process(delta: float) -> void:
	if _game_ended:
		return

	if GameState.is_paused:
		return

	_total_game_time += delta
	GameState.survival_time = _total_game_time
	# 连杀计时器
	GameState.update_kill_streak(delta)

	# 限时 Buff 计时
	_update_buffs(delta)

	# 环境星屑
	_spawn_ambient_stars(delta)

	# 震屏衰减
	_update_screen_shake(delta)

	# 动态视场呼吸
	_update_camera_zoom(delta)

	# 地图专属机制（星屑雨 / 减速寒潭 / 增益光柱 / 宝箱定时补充）
	_update_map_features(delta)

	# BOSS倒计时 & 生成
	if GameState.current_mode == "infinite":
		# 无尽模式：每 INFINITE_BOSS_INTERVAL 秒刷BOSS
		# 生成前检查 "boss" 组是否为空，避免旧 BOSS 仍存活时叠加生成
		if not _boss_spawned and _total_game_time >= _next_boss_time:
			if get_tree().get_nodes_in_group("boss").size() == 0:
				_spawn_boss()
	else:
		# 关卡模式：固定10分钟刷BOSS
		if not _boss_spawned and _total_game_time > BOSS_SPAWN_TIME - BOSS_COUNTDOWN_START:
			if not _boss_countdown_active:
				_boss_countdown_active = true
				EventBus.boss_countdown_started.emit(int(BOSS_SPAWN_TIME - _total_game_time))
			var remaining: int = int(BOSS_SPAWN_TIME - _total_game_time)
			# 仅在 remaining 变化时发射信号，避免 60fps 同值刷屏
			if remaining > 0 and remaining % 5 == 0 and remaining != _last_countdown_tick:
				_last_countdown_tick = remaining
				EventBus.boss_countdown_tick.emit(remaining)
		if not _boss_spawned and _total_game_time >= BOSS_SPAWN_TIME:
			_spawn_boss()

		# 15分钟通关
		if _total_game_time >= TOTAL_GAME_TIME and not _game_ended:
			_game_victory()


func _start_game() -> void:
	GameState.reset_game_data()
	GameState.init_rng(GameState.game_seed)
	GameState.apply_meta_bonuses()
	# 刷新地图配置（局前可能切换）
	_map_config = GameState.get_current_map_config()
	MAP_RADIUS = _map_config.get("radius", 800.0)
	_generate_bg_texture()
	_generate_obstacles()
	_setup_map_features()
	# 边界形状同步新半径
	_update_boundary_radius()
	_boss_spawned = false
	_boss_countdown_active = false
	_game_ended = false
	_game_settled = false
	_settled_gold = 0
	_settled_kills = 0
	_settled_survival = 0.0
	_total_game_time = 0.0
	_next_boss_time = BOSS_SPAWN_TIME
	_last_countdown_tick = -1
	if has_node("/root/AudioManager"):
		var am = get_node("/root/AudioManager")
		am.set_bgm_ducked(false)
		am.play_bgm_track("battle")

	# 强制重置全局状态（防止残留）
	Engine.time_scale = 1.0
	GameState.game_speed_mult = 1.0
	get_tree().paused = false
	GameState.is_paused = false
	GameState.is_game_over = false

	# 确保玩家和摄像机在地图中心
	if is_instance_valid(player):
		player._spawn_protected = true
		player.global_position = Vector2.ZERO
		player.velocity = Vector2.ZERO
	if is_instance_valid(camera):
		camera.global_position = Vector2.ZERO
		camera.reset_smoothing()

	# 重置升级面板状态
	if level_up_panel and level_up_panel.has_method("reset_for_new_game"):
		level_up_panel.reset_for_new_game()

	# 连接玩家死亡信号
	if not EventBus.player_died.is_connected(_on_player_died):
		EventBus.player_died.connect(_on_player_died)
	# 连接震屏
	if not EventBus.screen_shake_requested.is_connected(_on_screen_shake):
		EventBus.screen_shake_requested.connect(_on_screen_shake)
	# 击杀 BOSS → 关卡模式立即胜利（D-7）
	if not EventBus.boss_killed.is_connected(_on_boss_killed):
		EventBus.boss_killed.connect(_on_boss_killed)
	# BOSS 阶段切换台词
	if not EventBus.boss_phase_changed.is_connected(_on_boss_phase):
		EventBus.boss_phase_changed.connect(_on_boss_phase)
	# 拾取增益道具
	if not EventBus.item_picked_up.is_connected(_on_item_picked_up):
		EventBus.item_picked_up.connect(_on_item_picked_up)
	# 成就判定
	if not EventBus.player_level_up.is_connected(_ach_on_level):
		EventBus.player_level_up.connect(_ach_on_level)
	if not EventBus.enemy_killed.is_connected(_ach_on_kill):
		EventBus.enemy_killed.connect(_ach_on_kill)
	if not EventBus.game_time_updated.is_connected(_ach_on_time):
		EventBus.game_time_updated.connect(_ach_on_time)
	if not EventBus.super_weapon_synthesized.is_connected(_ach_on_super):
		EventBus.super_weapon_synthesized.connect(_ach_on_super)
	# 剑圣·剑气纵横（击杀触发）
	if not EventBus.enemy_killed.is_connected(_on_kill_sword):
		EventBus.enemy_killed.connect(_on_kill_sword)

	# 镜头史诗缩放
	if not EventBus.super_weapon_synthesized.is_connected(_on_epic_moment):
		EventBus.super_weapon_synthesized.connect(_on_epic_moment)
	if not EventBus.boss_killed.is_connected(_on_boss_killed_epic):
		EventBus.boss_killed.connect(_on_boss_killed_epic)

	# 新手引导触发器
	if not EventBus.player_moved.is_connected(_tut_on_first_move):
		EventBus.player_moved.connect(_tut_on_first_move)
	if not EventBus.player_level_up.is_connected(_tut_on_first_level):
		EventBus.player_level_up.connect(_tut_on_first_level)
	if not EventBus.enemy_spawned.is_connected(_tut_on_first_enemy):
		EventBus.enemy_spawned.connect(_tut_on_first_enemy)
	if not EventBus.gold_collected.is_connected(_tut_on_first_gold):
		EventBus.gold_collected.connect(_tut_on_first_gold)
	if not EventBus.boss_countdown_started.is_connected(_tut_on_first_boss):
		EventBus.boss_countdown_started.connect(_tut_on_first_boss)

	# 给初始武器
	_grant_starting_weapon()

	# 应用已保存的音量设置，确保游戏开始时音效生效
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").apply_saved_volumes()

	EventBus.game_started.emit()

	# 新手引导：首步立即弹出（不等玩家移动），避免玩家已开战才弹出指引
	call_deferred("_start_tutorial_immediate")


func _setup_pools() -> void:
	# 投射物对象池（pool 挂 Main 下 → PAUSABLE，暂停时一并冻结）
	if get_tree().get_first_node_in_group("projectile_pool"):
		return
	var pp := ObjectPool.new()
	pp.scene = load("res://scenes/weapons/magic_bolt_projectile.tscn")
	pp.initial_size = 64
	pp.max_size = 500
	pp.add_to_group("projectile_pool")
	add_child(pp)


func _setup_joystick() -> void:
	if get_tree().get_first_node_in_group("joystick"):
		return
	var vj = load("res://scripts/ui/virtual_joystick.gd").new()
	add_child(vj)


func _setup_cheat() -> void:
	if get_tree().get_first_node_in_group("cheat"):
		return
	var cm = load("res://scripts/ui/cheat_menu.gd").new()
	add_child(cm)


func _setup_tutorial() -> void:
	if get_tree().get_first_node_in_group("tutorial"):
		return
	var tut = load("res://scripts/ui/tutorial_overlay.gd").new()
	add_child(tut)


func _grant_starting_weapon() -> void:
	# 按角色给初始武器
	var wid := "magic_bolt"
	match GameState.current_character:
		"argo": wid = "sword_orbit"
		"selene": wid = "piercing_arrow"
		"little_fried_egg": wid = "lava_zone"
		_: wid = "magic_bolt"
	var path := "res://scenes/weapons/%s.tscn" % wid
	if ResourceLoader.exists(path):
		var weapon = load(path).instantiate()
		player.add_child(weapon)
		GameState.active_weapons[wid] = 1
	SaveSystem.record_weapon_usage(wid)
	GameState.apply_character_passive()


func _spawn_boss() -> void:
	_boss_spawned = true
	EventBus.boss_spawned.emit()
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_bgm_track("boss")
	EventBus.screen_shake_requested.emit(12.0, 0.5)

	# BOSS降临音效
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sfx_boss_spawn()

	# BOSS降临大字提示
	_show_boss_title()

	var boss_scene = load("res://scenes/enemies/boss_shadow_lord.tscn")
	if boss_scene:
		var boss = boss_scene.instantiate()
		boss.global_position = player.global_position + Vector2(200, 0)
		add_child(boss)
	EventBus.boss_countdown_tick.emit(0)


func _show_boss_title() -> void:
	var title = Label.new()
	title.text = "👑 暗影领主降临！"
	title.add_theme_font_size_override("font_size", 36)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.offset_top = 60
	title.modulate = Color(1, 1, 1, 0)
	title.z_index = 100
	add_child(title)

	var t = create_tween()
	t.tween_property(title, "modulate:a", 1.0, 0.3)
	t.tween_interval(2.0)
	t.tween_property(title, "modulate:a", 0.0, 0.5)
	t.tween_callback(title.queue_free)


func _on_boss_phase(phase: int) -> void:
	match phase:
		2: _show_phase_title("💀 深渊觉醒！")
		3: _show_phase_title("🔥 末日审判！")


func _show_phase_title(text: String) -> void:
	var title = Label.new()
	title.text = text
	title.add_theme_font_size_override("font_size", 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_anchors_preset(Control.PRESET_CENTER)
	title.modulate = Color(1, 0.3, 0.3, 0)
	title.z_index = 100
	add_child(title)
	var t = create_tween()
	t.tween_property(title, "modulate:a", 1.0, 0.3)
	t.tween_interval(1.5)
	t.tween_property(title, "modulate:a", 0.0, 0.5)
	t.tween_callback(title.queue_free)


# ─── 限时增益 Buff ───

func _update_buffs(delta: float) -> void:
	if GameState.active_buffs.is_empty():
		return
	for id in GameState.active_buffs.keys():
		GameState.active_buffs[id] -= delta
		if GameState.active_buffs[id] <= 0.0:
			GameState.active_buffs.erase(id)
			_clear_buff(id)


func _clear_buff(id: String) -> void:
	match id:
		"buff_damage": GameState.damage_buff_mult = 1.0
		"buff_speed": GameState.speed_buff_mult = 1.0
		"buff_exp": GameState.exp_buff_mult = 1.0
		"invincible": GameState.invincible_buff = false


func _on_item_picked_up(item_type: String, _data: Dictionary) -> void:
	match item_type:
		"buff_damage":
			GameState.damage_buff_mult = 1.5
			GameState.active_buffs["buff_damage"] = 8.0
		"buff_speed":
			GameState.speed_buff_mult = 1.4
			GameState.active_buffs["buff_speed"] = 8.0
		"buff_exp":
			GameState.exp_buff_mult = 2.0
			GameState.active_buffs["buff_exp"] = 10.0
		"invincible":
			GameState.invincible_buff = true
			GameState.active_buffs["invincible"] = 5.0
		"magnet":
			_magnet_all_gems()
		"clear_bomb":
			_clear_all_enemies()


func _magnet_all_gems() -> void:
	for gem in get_tree().get_nodes_in_group("gem"):
		if is_instance_valid(gem) and gem.has_method("enable_magnet"):
			gem.enable_magnet(player)


func _clear_all_enemies() -> void:
	EventBus.screen_shake_requested.emit(6.0, 0.2)
	# 清屏炸弹伤害随玩家伤害和生存时间缩放，避免后期形同虚设
	var bomb_base = GameState.base_damage * GameState.get_damage_multiplier()
	var time_scale = 1.0 + _total_game_time / 300.0  # 每5分钟翻一倍基准
	var bomb_damage = bomb_base * 50.0 * time_scale
	for enemy in get_tree().get_nodes_in_group("enemy"):
		# 跳过 BOSS，清屏炸弹不应秒杀 BOSS
		if enemy.is_in_group("boss"):
			continue
		if is_instance_valid(enemy) and enemy.has_method("take_damage"):
			enemy.take_damage(bomb_damage)


# ─── 成就判定 ───

func _ach(id: String) -> void:
	if SaveSystem.unlock_achievement(id):
		EventBus.achievement_unlocked.emit(id)


func _ach_on_level(_lv: int) -> void:
	_ach("first_level")


func _ach_on_kill(_t, _p, _e, _g) -> void:
	if GameState.kills >= 1000:
		_ach("kill_1000")
	elif GameState.kills >= 500:
		_ach("kill_500")
	elif GameState.kills >= 100:
		_ach("kill_100")


func _ach_on_time(s: float) -> void:
	if s >= 900.0:
		_ach("survive_15min")
	elif s >= 300.0:
		_ach("survive_5min")


func _ach_on_super(_n) -> void:
	_ach("first_super")


# ─── 剑圣·剑气纵横：近战击杀 10% 概率释放 360° 剑气 ───

func _on_kill_sword(_t, _pos, _e, _g) -> void:
	if _sword_wave_active or GameState.current_character != "argo":
		return
	if GameState.rng.randf() >= 0.10:
		return
	_sword_wave_active = true
	_sword_wave()
	_sword_wave_active = false


func _sword_wave() -> void:
	if not is_instance_valid(player):
		return
	EventBus.screen_shake_requested.emit(3.0, 0.1)
	var center: Vector2 = player.global_position
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(enemy) and center.distance_to(enemy.global_position) < 160.0:
			if enemy.has_method("take_damage"):
				enemy.take_damage(30.0)
	var ring := Sprite2D.new()
	ring.texture = _make_wave_tex()
	ring.global_position = center
	ring.modulate = Color(0.8, 0.95, 1.0, 0.85)
	get_tree().current_scene.add_child(ring)
	var t := create_tween()
	t.tween_property(ring, "scale", Vector2(3.2, 3.2), 0.3)
	t.parallel().tween_property(ring, "modulate:a", 0.0, 0.3)
	t.tween_callback(ring.queue_free)


static var _wave_tex: ImageTexture = null

func _make_wave_tex() -> Texture2D:
	if _wave_tex:
		return _wave_tex
	var size := 100
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := size / 2
	for x in range(size):
		for y in range(size):
			var d := Vector2(x - c, y - c).length()
			if d <= c - 1 and d >= c - 6:
				img.set_pixel(x, y, Color(0.85, 0.95, 1.0, 0.9))
	_wave_tex = ImageTexture.create_from_image(img)
	return _wave_tex


func _on_boss_killed() -> void:
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_bgm_track("battle")
	SaveSystem.unlock_character("argo")  # 击杀 BOSS 解锁剑圣
	_ach("kill_boss")

	# Mega-Evolution：25% 概率掉落融合宝箱（无尽模式也适用）
	if GameState.super_weapons.size() >= 2 and GameState.rng.randf() < 0.25:
		_drop_mega_chest()

	# 关卡模式：击杀 BOSS 即胜利（无尽模式继续生存）
	if _game_ended:
		return
	if GameState.current_mode == "level":
		_game_victory()
	else:
		# 无尽模式：重置 BOSS 状态，安排下一个 BOSS 的生成时间
		_boss_spawned = false
		_next_boss_time = _total_game_time + INFINITE_BOSS_INTERVAL


func _drop_mega_chest() -> void:
	"""掉落融合宝箱，拾取后开放 Mega-Evolution"""
	var chest := Sprite2D.new()
	var tex := _make_chest_tex()
	chest.texture = tex
	chest.global_position = player.global_position + Vector2(GameState.rng.randf_range(-60, 60), GameState.rng.randf_range(-60, 60))
	chest.z_index = 10
	get_tree().current_scene.add_child(chest)

	# 拾取范围
	var area := Area2D.new()
	area.collision_layer = 0
	area.collision_mask = 0
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 30.0
	shape.shape = circle
	area.add_child(shape)
	chest.add_child(area)

	# 闪烁提示
	var flash := create_tween().set_loops()
	flash.tween_property(chest, "modulate:a", 0.5, 0.4)
	flash.tween_property(chest, "modulate:a", 1.0, 0.4)

	# 检测玩家靠近拾取
	var check := create_tween().set_loops()
	check.tween_interval(0.2)
	var die_ref: Tween = null
	check.tween_callback(func():
		if not is_instance_valid(chest):
			return
		if chest.global_position.distance_to(player.global_position) < 40.0:
			flash.kill()
			check.kill()
			if die_ref and die_ref.is_valid():
				die_ref.kill()
			chest.queue_free()
			GameState.mega_evolution_available = true
			# 大字提示
			_show_mega_hint()
	)

	# 30 秒后消失
	var die := create_tween()
	die_ref = die
	die.tween_interval(30.0)
	die.tween_callback(chest.queue_free)


func _show_mega_hint() -> void:
	# 挂到 HUD（CanvasLayer）而非世界坐标，确保玩家远离原点时也能看到提示
	var host: Node = get_node_or_null("HUD")
	if not host:
		host = get_tree().current_scene
	var label := Label.new()
	label.text = "🌀 融合之力！下一轮升级触发双重超武！"
	label.add_theme_font_size_override("font_size", 26)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	label.offset_top = 120
	label.modulate = Color(0.85, 0.55, 1.0, 0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(label)
	var t := label.create_tween()
	t.tween_property(label, "modulate:a", 1.0, 0.3)
	t.tween_interval(3.0)
	t.tween_property(label, "modulate:a", 0.0, 0.5)
	t.tween_callback(label.queue_free)


static var _chest_tex: ImageTexture = null

func _make_chest_tex() -> Texture2D:
	if _chest_tex:
		return _chest_tex
	var img := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# 画一个简单宝箱: 金色方块 + 紫色光芒
	for x in range(4, 20):
		for y in range(6, 20):
			img.set_pixel(x, y, Color(1.0, 0.85, 0.2, 1.0))
	for x in range(8, 16):
		for y in range(3, 7):
			img.set_pixel(x, y, Color(0.8, 0.5, 1.0, 1.0))
	_chest_tex = ImageTexture.create_from_image(img)
	return _chest_tex


var _settled_gold: int = 0
var _settled_kills: int = 0
var _settled_survival: float = 0.0

func _record_incremental_settlement() -> void:
	"""增量写入存档，避免通关后转入无尽模式再次阵亡时重复计算第一阶段收益"""
	var delta_gold := maxi(0, GameState.gold_earned - _settled_gold)
	var delta_kills := maxi(0, GameState.kills - _settled_kills)
	var delta_time := maxf(0.0, _total_game_time - _settled_survival)
	if _settled_survival > 0.0:
		# 已结算过通关局：仅追加增量金币/击杀/时长，不重复增加 total_games
		SaveSystem.data["total_gold"] += delta_gold
		SaveSystem.data["total_kills"] += delta_kills
		SaveSystem.data["total_playtime"] = float(SaveSystem.data.get("total_playtime", 0.0)) + delta_time
		if _total_game_time > float(SaveSystem.data.get("highest_survival", 0.0)):
			SaveSystem.data["highest_survival"] = _total_game_time
		if SaveSystem.data["total_kills"] >= 10000:
			SaveSystem.unlock_character("selene")
		GameState.total_playtime = float(SaveSystem.data["total_playtime"])
		SaveSystem.save_game()
	else:
		SaveSystem.add_game_result(GameState.gold_earned, GameState.kills, _total_game_time)
	_settled_gold = GameState.gold_earned
	_settled_kills = GameState.kills
	_settled_survival = _total_game_time


func _game_victory() -> void:
	if _game_settled:
		return
	_game_settled = true
	_game_ended = true
	GameState.is_game_over = true
	# 胜利音效
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sfx_victory()
	var stats = {
		"kills": GameState.kills,
		"survival_time": _total_game_time,
		"gold": GameState.gold_earned,
		"level": GameState.player_level,
		"healing": GameState.total_healing_received,
		"max_streak": GameState.max_kill_streak,
		"character": GameState.current_character,
		"super_weapons": GameState.super_weapons.duplicate(),
		"reason": "victory"
	}
	_record_incremental_settlement()
	EventBus.game_over.emit("victory", stats)


# D-7：关卡模式击杀 BOSS 后，允许玩家通过结算面板"继续无尽"按钮转入无尽模式
func _transition_to_endless() -> void:
	# 恢复游戏循环并允许无尽阶段最终阵亡时再次弹出结算（增量记账）
	_game_ended = false
	_game_settled = false
	GameState.is_game_over = false
	GameState.is_paused = false
	GameState.modal_active = false
	# 切换为无尽模式
	GameState.current_mode = "infinite"
	Engine.time_scale = 1.0
	get_tree().paused = false
	# 重置 BOSS 生成状态：5 分钟后刷新下一个 BOSS
	_boss_spawned = false
	_next_boss_time = _total_game_time + INFINITE_BOSS_INTERVAL
	# 同步刷新 HUD 模式标签
	var hud = get_node_or_null("HUD")
	if hud and hud.get("mode_label"):
		hud.mode_label.text = "♾️ 无尽"


# UI "继续无尽"按钮入口：从胜利结算转入无尽模式并隐藏结算面板
func continue_as_endless() -> void:
	_transition_to_endless()
	if has_node("GameOverPanel"):
		get_node("GameOverPanel").visible = false


func _game_defeat() -> void:
	if _game_settled:
		return
	_game_settled = true
	_game_ended = true
	GameState.is_game_over = true
	var stats = {
		"kills": GameState.kills,
		"survival_time": _total_game_time,
		"gold": GameState.gold_earned,
		"level": GameState.player_level,
		"healing": GameState.total_healing_received,
		"max_streak": GameState.max_kill_streak,
		"character": GameState.current_character,
		"super_weapons": GameState.super_weapons.duplicate(),
		"reason": "death"
	}
	_record_incremental_settlement()
	EventBus.game_over.emit("death", stats)


func _on_player_died() -> void:
	if GameState.revive_count < GameState.max_revive_count:
		_show_revive_prompt()
	else:
		_game_defeat()


func _show_revive_prompt() -> void:
	GameState.revive_count += 1
	# 先恢复血量/状态，再广播，确保 HUD 刷到正确值
	player.current_health = player.max_health * 0.5
	player.is_dead = false
	player.state = Player.PlayerState.NORMAL
	# 复活后给予 2 秒无敌帧，防止刚起身即被集火秒杀
	player.invincible_timer = 2.0
	if player.collision_shape:
		player.collision_shape.set_deferred("disabled", false)
	Engine.time_scale = 1.0   # 取消死亡慢动作残留
	EventBus.player_revived.emit()


func request_exit_game() -> void:
	# 暂停菜单"返回主菜单/重新开始"入口：提前结算本局，避免 total_games 不增长导致小煎蛋无法解锁
	if _game_settled:
		return
	_game_settled = true
	_game_ended = true
	GameState.is_game_over = true
	SaveSystem.add_game_result(GameState.gold_earned, GameState.kills, _total_game_time)


func _calculate_exit_penalty() -> Dictionary:
	var t = _total_game_time
	var penalty = {"exp_pct": 1.0, "gold_pct": 1.0, "score_pct": 1.0}

	if t < 60:
		penalty = {"exp_pct": 0.0, "gold_pct": 0.0, "score_pct": 0.0}
	elif t < 180:
		penalty = {"exp_pct": 0.5, "gold_pct": 0.3, "score_pct": 0.3}
	elif t < 300:
		penalty = {"exp_pct": 0.7, "gold_pct": 0.5, "score_pct": 0.5}
	elif t < 600:
		penalty = {"exp_pct": 0.85, "gold_pct": 0.7, "score_pct": 0.7}

	return penalty


func _on_game_paused() -> void:
	GameState.is_paused = true


func _on_game_resumed() -> void:
	GameState.is_paused = false


# ─── 工具 ───

func _get_screen_center() -> Vector2:
	return camera.global_position


func _get_viewport_size() -> Vector2:
	return get_viewport().get_visible_rect().size


func _update_boundary_radius() -> void:
	var boundary = get_node_or_null("MapBoundary") as StaticBody2D
	if boundary:
		_rebuild_boundary_segments(boundary)


# ─── 地图专属特色机制（草原星屑雨 / 地牢寒潭减速 / 水晶洞星能光柱 / 可破坏宝箱）───

func _pick_safe_map_point(min_dist: float, margin: float = 40.0) -> Vector2:
	var rng := GameState.rng
	var max_r: float = maxf(min_dist + 20.0, MAP_RADIUS - margin - 40.0)
	for _attempt in range(30):
		var ang: float = rng.randf() * TAU
		var d: float = rng.randf_range(min_dist, max_r)
		var pt := Vector2(cos(ang), sin(ang)) * d
		if not is_point_blocked(pt, margin):
			return pt
	return Vector2(min_dist, 0.0)


func _setup_map_features() -> void:
	if not is_instance_valid(_map_features_node):
		_map_features_node = Node2D.new()
		_map_features_node.name = "MapFeatures"
		_map_features_node.z_index = 1  # 高于 Main 背景纹理(0)，低于玩家与武器
		add_child(_map_features_node)
	else:
		for ch in _map_features_node.get_children():
			_map_features_node.remove_child(ch)
			ch.queue_free()

	_slow_zones.clear()
	_buff_pillars.clear()
	_feature_tick = 0.0
	_stardust_timer = 15.0
	_pillar_shift_timer = 28.0
	_crate_respawn_timer = 45.0
	GameState.zone_damage_mult = 1.0
	GameState.zone_slow_amount = 0.0

	# 1. 生成地图专属补给宝箱
	var crate_count: int = int(_map_config.get("crate_count", 6))
	for _i in range(crate_count):
		_spawn_map_crate()

	# 2. 按地图特色生成地形交互区
	var feat: String = str(_map_config.get("feature", ""))
	if feat == "slow_zones":
		for _i in range(5):
			_spawn_slow_zone()
	elif feat == "buff_pillars":
		for _i in range(2):
			_spawn_buff_pillar()


func _spawn_map_crate() -> void:
	if not is_instance_valid(_map_features_node):
		return
	var crate := DestructibleCrate.new()
	crate.map_theme = GameState.current_map
	crate.global_position = _pick_safe_map_point(160.0, 32.0)
	_map_features_node.add_child(crate)


func _spawn_slow_zone() -> void:
	var radius: float = 95.0
	var pos := _pick_safe_map_point(180.0, 50.0)
	var zone_node := Node2D.new()
	zone_node.global_position = pos
	var vis := VFX.make_glow(Color(0.18, 0.74, 0.92), radius * 2.15, 0.38)
	zone_node.add_child(vis)
	var ring := VFX.make_shockwave(Color(0.48, 0.90, 1.0, 0.62), radius)
	zone_node.add_child(ring)
	# 内部冰晶六芒星线框（缓慢旋转，一眼识别为寒潭减速区）
	var hex := Line2D.new()
	var hpts := PackedVector2Array()
	for i in range(6):
		var a := float(i) * TAU / 6.0
		hpts.append(Vector2(cos(a), sin(a)) * (radius * 0.58))
	hex.points = hpts
	hex.closed = true
	hex.width = 1.8
	hex.default_color = Color(0.65, 0.95, 1.0, 0.42)
	zone_node.add_child(hex)
	var t := zone_node.create_tween().set_loops()
	t.tween_property(hex, "rotation", TAU, 12.0).from(0.0)
	_map_features_node.add_child(zone_node)
	_slow_zones.append({"pos": pos, "radius": radius, "node": zone_node})


func _spawn_buff_pillar() -> void:
	var radius: float = 105.0
	var pos := _pick_safe_map_point(170.0, 50.0)
	var pillar := Node2D.new()
	pillar.global_position = pos
	var glow := VFX.make_glow(Color(0.78, 0.40, 1.0), radius * 2.25, 0.46)
	pillar.add_child(glow)
	var ring := VFX.make_shockwave(Color(1.0, 0.84, 0.35, 0.82), radius)
	pillar.add_child(ring)
	# 双层反向旋转星盘阵法，提示玩家站入吃 +30% 伤害
	var star1 := Line2D.new()
	var spts := PackedVector2Array()
	for i in range(8):
		var a := float(i) * TAU / 8.0
		var rr := radius * (0.72 if (i & 1) == 0 else 0.42)
		spts.append(Vector2(cos(a), sin(a)) * rr)
	star1.points = spts
	star1.closed = true
	star1.width = 2.0
	star1.default_color = Color(1.0, 0.86, 0.40, 0.55)
	pillar.add_child(star1)
	var t := pillar.create_tween().set_loops()
	t.set_parallel(true)
	t.tween_property(star1, "rotation", TAU, 8.0).from(0.0)
	var t2 := pillar.create_tween().set_loops()
	t2.tween_property(glow, "modulate:a", 0.65, 0.9)
	t2.tween_property(glow, "modulate:a", 0.32, 0.9)
	_map_features_node.add_child(pillar)
	_buff_pillars.append({"pos": pos, "radius": radius, "node": pillar})


func _update_map_features(delta: float) -> void:
	if GameState.is_paused or GameState.is_game_over:
		return

	# 宝箱周期补充（场上少于 4 个时补 1 个）
	_crate_respawn_timer -= delta
	if _crate_respawn_timer <= 0.0:
		_crate_respawn_timer = 45.0
		if get_tree().get_nodes_in_group("crate").size() < 4:
			_spawn_map_crate()

	var feat: String = str(_map_config.get("feature", ""))

	# 草原：每 35 秒降落星屑雨
	if feat == "stardust_rain":
		_stardust_timer -= delta
		if _stardust_timer <= 0.0:
			_stardust_timer = 35.0
			_trigger_stardust_rain()

	# 水晶洞：每 28 秒轮换星能增益光柱位置
	elif feat == "buff_pillars":
		_pillar_shift_timer -= delta
		if _pillar_shift_timer <= 0.0:
			_pillar_shift_timer = 28.0
			for bp in _buff_pillars:
				var new_pos := _pick_safe_map_point(170.0, 50.0)
				bp["pos"] = new_pos
				if is_instance_valid(bp["node"]):
					bp["node"].global_position = new_pos

	# 每 0.2s 检测一次玩家/敌人与地牢寒潭、水晶光柱的交互
	_feature_tick += delta
	if _feature_tick < 0.2:
		return
	_feature_tick = 0.0

	var p_pos := player.global_position if is_instance_valid(player) else Vector2.ZERO

	# 地牢减速寒潭检测
	if not _slow_zones.is_empty():
		var in_slow := false
		for sz in _slow_zones:
			var r: float = float(sz["radius"])
			if p_pos.distance_squared_to(sz["pos"]) <= r * r:
				in_slow = true
				break
		GameState.zone_slow_amount = 0.25 if in_slow else 0.0

		for enemy in GameState.get_cached_group("enemy"):
			if not is_instance_valid(enemy) or not enemy.has_method("apply_slow"):
				continue
			for sz in _slow_zones:
				var r: float = float(sz["radius"])
				if enemy.global_position.distance_squared_to(sz["pos"]) <= r * r:
					enemy.apply_slow(0.35, 0.5)
					break
	else:
		GameState.zone_slow_amount = 0.0

	# 水晶洞星能增益光柱检测
	if not _buff_pillars.is_empty():
		var in_pillar := false
		for bp in _buff_pillars:
			var r: float = float(bp["radius"])
			if p_pos.distance_squared_to(bp["pos"]) <= r * r:
				in_pillar = true
				break
		GameState.zone_damage_mult = 1.30 if in_pillar else 1.0
		if in_pillar and is_instance_valid(player) and not player.is_dead and player.has_method("heal"):
			if player.current_health < player.max_health:
				player.heal(0.25)  # 0.2s 一次 => +1.25 HP/s 微回血
	else:
		GameState.zone_damage_mult = 1.0


func _trigger_stardust_rain() -> void:
	"""草原专属事件：降落 6 颗星屑陨星（1.1s 预警后落地 AOE 伤害敌人并掉经验）"""
	if not is_instance_valid(player) or not is_instance_valid(_map_features_node):
		return
	var tm = get_tree().get_first_node_in_group("toast_manager")
	if tm and tm.has_method("show_system"):
		tm.show_system("🌠 星屑雨降临！引怪进金色光圈可造成陨星伤害！")
	var base_pos := player.global_position
	var rng := GameState.rng
	for _i in range(6):
		var ang: float = rng.randf() * TAU
		var d: float = rng.randf_range(90.0, 320.0)
		var strike_pos := base_pos + Vector2(cos(ang), sin(ang)) * d
		if strike_pos.length() > MAP_RADIUS - 60.0:
			strike_pos = strike_pos.normalized() * (MAP_RADIUS - 60.0)
		var warn := VFX.make_shockwave(Color(1.0, 0.85, 0.30, 0.75), 95.0)
		warn.global_position = strike_pos
		warn.scale = Vector2.ONE * 0.2
		_map_features_node.add_child(warn)
		var target_scale := Vector2.ONE * (95.0 * 2.0 / 128.0)
		var tw := warn.create_tween()
		tw.tween_property(warn, "scale", target_scale, 1.1).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func():
			if is_instance_valid(warn):
				warn.queue_free()
			_resolve_stardust_impact(strike_pos)
		)


func _resolve_stardust_impact(pos: Vector2) -> void:
	if _game_ended or GameState.is_game_over:
		return
	VFX.spawn_kill_burst(pos, Color(1.0, 0.88, 0.38), 8)
	var dmg: float = 28.0 + float(GameState.player_level) * 4.0
	const IMPACT_R_SQ := 95.0 * 95.0
	for enemy in GameState.get_cached_group("enemy"):
		if not is_instance_valid(enemy):
			continue
		if enemy.global_position.distance_squared_to(pos) <= IMPACT_R_SQ:
			if enemy.has_method("take_damage"):
				enemy.take_damage(dmg, true)
			EventBus.damage_number_requested.emit(enemy.global_position + Vector2(0, -18), dmg, true, 3)
	var spawner = get_tree().get_first_node_in_group("spawner")
	if spawner and spawner.has_method("spawn_pickup"):
		spawner.spawn_pickup(pos, "exp", 12, 0)


# ─── 震屏 ───

func _on_screen_shake(amplitude: float, duration: float) -> void:
	if not SaveSystem.get_setting("screen_shake"):
		return
	# 计算当前实际振幅（按线性衰减后的剩余比例），避免被即将结束的弱震屏拦截强请求
	var current_amplitude: float = 0.0
	if _shake_total_duration > 0.0:
		var decay_ratio: float = clampf(1.0 - (_shake_elapsed / _shake_total_duration), 0.0, 1.0)
		current_amplitude = _shake_amplitude * decay_ratio
	if amplitude <= current_amplitude:
		return  # 不强于当前实际震动则忽略
	_shake_amplitude = amplitude
	_shake_duration = duration
	_shake_total_duration = duration
	_shake_elapsed = 0.0
	_shake_priority = amplitude
	_camera_original_pos = camera.position


func _spawn_ambient_stars(delta: float) -> void:
	if not SaveSystem.get_setting("particles"):
		return
	# 史诗/结算时刻暂停星屑，避免氛围冲突
	if _epic_zoom_active or _game_ended:
		return
	_star_timer += delta
	if _star_timer < 1.2:
		return
	_star_timer = 0.0
	var cam_pos = camera.global_position if camera else Vector2.ZERO
	var vs = get_viewport().get_visible_rect().size
	for i in range(3):
		var pos = cam_pos + Vector2(
			GameState.rng.randf_range(-vs.x * 0.7, vs.x * 0.7),
			GameState.rng.randf_range(-vs.y * 0.5, -vs.y * 0.3)
		)
		var star = ColorRect.new()
		star.color = Color(0.6, 0.8, 1.0, GameState.rng.randf_range(0.3, 0.7))
		star.size = Vector2(2, 2)
		star.pivot_offset = Vector2(1, 1)
		get_tree().current_scene.add_child(star)
		star.global_position = pos
		var t = create_tween()
		var d = GameState.rng.randf_range(3.0, 6.0)
		t.tween_property(star, "global_position:y", pos.y + GameState.rng.randf_range(200, 400), d)
		t.parallel().tween_property(star, "color:a", 0.0, d)
		t.tween_callback(star.queue_free)


func _update_screen_shake(delta: float) -> void:
	if _shake_duration <= 0:
		camera.position = _camera_original_pos
		return
	_shake_elapsed += delta
	_shake_duration -= delta
	# 线性衰减：elapsed/total 从 0→1，decay 从 1→0
	var decay: float = 0.0
	if _shake_total_duration > 0.0:
		decay = clampf(1.0 - (_shake_elapsed / _shake_total_duration), 0.0, 1.0)
	camera.position = _camera_original_pos + Vector2(
		GameState.rng.randf_range(-_shake_amplitude, _shake_amplitude) * decay,
		GameState.rng.randf_range(-_shake_amplitude, _shake_amplitude) * decay
	)
	if _shake_duration <= 0:
		camera.position = _camera_original_pos
		_shake_amplitude = 0.0
		_shake_elapsed = 0.0
		_shake_total_duration = 0.0


# ─── 动态视场收缩 ───

func _update_camera_zoom(delta: float) -> void:
	if not camera:
		return

	# Epic zoom-in 优先
	if _epic_zoom_active:
		_epic_zoom_timer -= delta
		var t = clamp(1.0 - (_epic_zoom_timer / 0.7), 0.0, 1.0)  # 0→1 over 0.7s
		if _epic_zoom_timer <= 0:
			# 拉近阶段结束 → 开始平滑恢复
			_epic_zoom_active = false
			_target_zoom = CAMERA_ZOOM_DEFAULT
		else:
			# 0.7s 内快速拉近到 1.15x
			_target_zoom = lerpf(CAMERA_ZOOM_DEFAULT, CAMERA_ZOOM_EPIC_IN, t)
	else:
		# 根据敌人数量和玩家速度计算呼吸缩放
		var enemy_count = enemy_spawner.get_enemy_count()
		var move_factor = 0.0
		if is_instance_valid(player) and player is CharacterBody2D:
			var spd = player.velocity.length()
			var max_speed = GameState.get_effective_move_speed() * 1.5
			move_factor = clamp(spd / max(max_speed, 0.01), 0.0, 1.0)

		# 同屏怪 > 50 开始拉远，最高拉远到 0.85x
		var crowd_factor = clamp((enemy_count - 50) / 350.0, 0.0, 1.0)
		var zoom_factor = move_factor * 0.4 + crowd_factor * 0.6  # crowd 权重更大
		_target_zoom = lerpf(CAMERA_ZOOM_DEFAULT, CAMERA_ZOOM_OUT_MAX, zoom_factor)

	# 平滑插值
	var current = camera.zoom.x  # assume uniform zoom
	var new_zoom = lerpf(current, _target_zoom, delta * CAMERA_ZOOM_SMOOTH)
	camera.zoom = Vector2(new_zoom, new_zoom)


func _on_epic_moment(_name: String = "") -> void:
	"""超武合成 / BOSS击杀 → 史诗拉近"""
	_epic_zoom_active = true
	_epic_zoom_timer = 0.7
	_target_zoom = CAMERA_ZOOM_EPIC_IN
	EventBus.screen_shake_requested.emit(10.0, 0.3)


func _on_boss_killed_epic() -> void:
	"""BOSS 击杀时不触发震屏（_on_boss_killed 已发），仅镜头拉近"""
	_epic_zoom_active = true
	_epic_zoom_timer = 0.7
	_target_zoom = CAMERA_ZOOM_EPIC_IN


# ─── 信号连接 ───

# 注：ESC 暂停切换已移至 PauseMenu._input（ALWAYS 节点），Main 不再处理，
# 以保持 Main 为 PAUSABLE → 暂停时子节点（玩家/敌人/子弹）真正冻结。


func _pause_game() -> void:
	_on_game_paused()
	get_tree().paused = true
	EventBus.game_paused.emit()


func _resume_game() -> void:
	_on_game_resumed()
	get_tree().paused = false
	EventBus.game_resumed.emit()


# ─── 新手引导触发器 ───

func _get_tutorial() -> Node:
	return get_tree().get_first_node_in_group("tutorial")


func _start_tutorial_immediate() -> void:
	var tut = _get_tutorial()
	if not tut or not tut.has_method("should_show"):
		return
	if not tut.should_show("first_move"):
		return
	tut.start_tutorial()
	# 断开事件触发器，避免后续重复弹出
	EventBus.player_moved.disconnect(_tut_on_first_move)
	EventBus.player_level_up.disconnect(_tut_on_first_level)
	EventBus.enemy_spawned.disconnect(_tut_on_first_enemy)
	EventBus.gold_collected.disconnect(_tut_on_first_gold)
	EventBus.boss_countdown_started.disconnect(_tut_on_first_boss)


func _tut_on_first_move(_pos: Vector2) -> void:
	var tut = _get_tutorial()
	if not tut or not tut.has_method("should_show"):
		return
	if not tut.should_show("first_move"):
		return
	tut.start_tutorial()
	# 断开移动触发器，避免重复
	EventBus.player_moved.disconnect(_tut_on_first_move)


func _tut_on_first_level(_lv: int) -> void:
	var tut = _get_tutorial()
	if not tut or not tut.has_method("should_show"):
		return
	if not tut.should_show("first_level_up"):
		return
	if not tut.is_active():
		tut.start_tutorial()
	EventBus.player_level_up.disconnect(_tut_on_first_level)


func _tut_on_first_enemy(enemy: Node2D) -> void:
	var tut = _get_tutorial()
	if not tut or not tut.has_method("should_show"):
		return
	if not tut.should_show("first_enemy"):
		return
	if not tut.is_active():
		tut.start_tutorial()
	EventBus.enemy_spawned.disconnect(_tut_on_first_enemy)


func _tut_on_first_gold(amount: int) -> void:
	var tut = _get_tutorial()
	if not tut or not tut.has_method("should_show"):
		return
	if not tut.should_show("first_gold"):
		return
	if not tut.is_active():
		tut.start_tutorial()
	EventBus.gold_collected.disconnect(_tut_on_first_gold)


func _tut_on_first_boss(time_remaining: int) -> void:
	var tut = _get_tutorial()
	if not tut or not tut.has_method("should_show"):
		return
	if not tut.should_show("first_boss"):
		return
	if not tut.is_active():
		tut.start_tutorial()
	EventBus.boss_countdown_started.disconnect(_tut_on_first_boss)
