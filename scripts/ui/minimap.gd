# Minimap - 小地图 UI
extends Control

const MINIMAP_SIZE := Vector2(116, 116)
const DOT_PLAYER_SIZE := 5.0
const DOT_ENEMY_SIZE := 3.2
const DOT_COLOR_PLAYER := Color(0.35, 0.88, 1.0)
const DOT_COLOR_ENEMY := Color(1.0, 0.35, 0.38)
const DOT_COLOR_BOSS := Color(0.95, 0.30, 1.0)
const DOT_COLOR_OBSTACLE := Color(0.62, 0.70, 0.82, 0.65)
const BG_COLOR := Color(0.05, 0.08, 0.15, 0.72)
const BORDER_COLOR := Color(0.35, 0.58, 0.92, 0.75)
const MAP_BOUNDARY_COLOR := Color(0.45, 0.78, 1.0, 0.65)
const MAP_BOUNDARY_WARN_COLOR := Color(1.0, 0.32, 0.35, 0.92)
const EDGE_WARN_DIST := 120.0

var _player_node: Node2D = null
var _enemy_nodes: Array[Node2D] = []
var _update_timer: float = 0.0
const UPDATE_INTERVAL: float = 0.2


func _ready() -> void:
	# 精准置于右上角暂停按钮正下方，兼容全面屏安全区
	var sm := UITheme.get_safe_margins(get_viewport())
	var r_pad := 14.0 + float(sm["right"])
	var t_pad := 76.0 + float(sm["top"])
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -MINIMAP_SIZE.x - r_pad
	offset_top = t_pad
	offset_right = -r_pad
	offset_bottom = MINIMAP_SIZE.y + t_pad
	custom_minimum_size = MINIMAP_SIZE
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_update_timer += delta
	if _update_timer >= UPDATE_INTERVAL:
		_update_timer = 0.0
		_cache_positions()
		queue_redraw()


func _cache_positions() -> void:
	var players = GameState.get_cached_group("player")
	_player_node = players[0] if players.size() > 0 else null

	_enemy_nodes.clear()
	var enemies = GameState.get_cached_group("enemy")
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy is Node2D:
			_enemy_nodes.append(enemy)


func _draw() -> void:
	var center: Vector2 = MINIMAP_SIZE / 2.0
	var radar_r: float = MINIMAP_SIZE.x / 2.0
	var cfg: Dictionary = GameState.get_current_map_config()
	var map_radius: float = float(cfg.get("radius", 1800.0))
	# 大地图局部雷达视野：固定显示玩家周围 1100px 半径，细节清晰不缩成蚂蚁点
	var radar_view_r: float = minf(map_radius, 1100.0)
	var map_scale: float = radar_r / radar_view_r

	# 雷达底盘与外边框
	draw_circle(center, radar_r, BG_COLOR)
	draw_arc(center, radar_r - 1.0, 0, TAU, 64, BORDER_COLOR, 2.0)

	if not _player_node or not is_instance_valid(_player_node):
		return

	var player_pos: Vector2 = _player_node.global_position

	# 真实地图边界圆（以玩家相对坐标偏移，贴边 <=120px 变红预警）
	var map_center: Vector2 = center - player_pos * map_scale
	var map_r_px: float = map_radius * map_scale
	var dist_to_edge: float = map_radius - player_pos.length()
	var boundary_col: Color = MAP_BOUNDARY_WARN_COLOR if dist_to_edge <= EDGE_WARN_DIST else MAP_BOUNDARY_COLOR
	draw_arc(map_center, map_r_px, 0, TAU, 64, boundary_col, 2.0)

	# 绘制障碍物与地图特色交互点（减速区 / 星能光柱 / 补给宝箱）
	var main_node = get_tree().get_first_node_in_group("main")
	if main_node and main_node.has_method("get_map_feature_markers"):
		for m in main_node.get_map_feature_markers():
			var m_pos: Vector2 = center + (m["pos"] - player_pos) * map_scale
			if m_pos.distance_to(center) > radar_r - 3.0:
				continue
			var mtype: String = str(m["type"])
			if mtype == "slow":
				draw_circle(m_pos, maxf(4.0, float(m["radius"]) * map_scale), Color(0.22, 0.72, 0.88, 0.28))
			elif mtype == "buff":
				draw_circle(m_pos, maxf(4.5, float(m["radius"]) * map_scale), Color(0.85, 0.45, 1.0, 0.35))
				draw_arc(m_pos, maxf(4.5, float(m["radius"]) * map_scale), 0, TAU, 24, Color(1.0, 0.85, 0.35, 0.8), 1.2)
			elif mtype == "crate":
				draw_rect(Rect2(m_pos - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color(1.0, 0.86, 0.30, 0.92), true)

	if main_node and main_node.has_method("get_obstacle_data"):
		var obs_list: Array = main_node.get_obstacle_data()
		for obs in obs_list:
			var rel_pos: Vector2 = center + (obs["pos"] - player_pos) * map_scale
			if rel_pos.distance_to(center) > radar_r - 3.0:
				continue
			var sz: Vector2 = obs["size"] * map_scale
			var draw_sz := Vector2(maxf(3.0, sz.x), maxf(3.0, sz.y))
			draw_rect(Rect2(rel_pos - draw_sz * 0.5, draw_sz), DOT_COLOR_OBSTACLE, true)

	# 限制最多绘制100个敌人点，避免性能问题
	var max_draw: int = mini(_enemy_nodes.size(), 100)
	var step: int = maxi(1, _enemy_nodes.size() / max_draw)
	var idx := 0
	for i in range(0, _enemy_nodes.size(), step):
		if idx >= max_draw:
			break
		var enemy = _enemy_nodes[i]
		if not is_instance_valid(enemy):
			continue
		var pos: Vector2 = enemy.global_position
		var minimap_pos = center + (pos - player_pos) * map_scale
		if minimap_pos.distance_to(center) > radar_r - 3.0:
			continue
		var is_boss = enemy.is_in_group("boss")
		if is_boss:
			var pulse_radius = DOT_ENEMY_SIZE + 3.0 + sin(Time.get_ticks_msec() / 200.0) * 2.0
			draw_circle(minimap_pos, pulse_radius, Color(DOT_COLOR_BOSS.r, DOT_COLOR_BOSS.g, DOT_COLOR_BOSS.b, 0.3))
		var color = DOT_COLOR_BOSS if is_boss else DOT_COLOR_ENEMY
		draw_circle(minimap_pos, DOT_ENEMY_SIZE, color)
		idx += 1

	# 玩家始终位于小地图中心
	draw_circle(center, DOT_PLAYER_SIZE, DOT_COLOR_PLAYER)
	draw_circle(center, DOT_PLAYER_SIZE + 2.0, Color(DOT_COLOR_PLAYER.r, DOT_COLOR_PLAYER.g, DOT_COLOR_PLAYER.b, 0.3))
