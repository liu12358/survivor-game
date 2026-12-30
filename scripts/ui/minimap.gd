# Minimap - 小地图 UI
extends Control

const MINIMAP_SIZE := Vector2(116, 116)
const DOT_PLAYER_SIZE := 5.0
const DOT_ENEMY_SIZE := 3.2
const DOT_COLOR_PLAYER := Color(0.35, 0.88, 1.0)
const DOT_COLOR_ENEMY := Color(1.0, 0.35, 0.38)
const DOT_COLOR_BOSS := Color(0.95, 0.30, 1.0)
const BG_COLOR := Color(0.05, 0.08, 0.15, 0.72)
const BORDER_COLOR := Color(0.35, 0.58, 0.92, 0.75)

var _player_node: Node2D = null
var _enemy_nodes: Array[Node2D] = []
var _update_timer: float = 0.0
const UPDATE_INTERVAL: float = 0.2


func _ready() -> void:
	# 精准置于右上角暂停按钮（bottom=66）正下方，彻底避免重叠
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -MINIMAP_SIZE.x - 14
	offset_top = 76
	offset_right = -14
	offset_bottom = MINIMAP_SIZE.y + 76
	custom_minimum_size = MINIMAP_SIZE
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
	var center = MINIMAP_SIZE / 2.0
	var cfg = GameState.get_current_map_config()
	var map_radius = float(cfg.get("radius", 800.0))
	var map_scale = MINIMAP_SIZE.x / (map_radius * 2.0)

	draw_circle(center, MINIMAP_SIZE.x / 2.0, BG_COLOR)
	draw_arc(center, MINIMAP_SIZE.x / 2.0 - 1, 0, TAU, 64, BORDER_COLOR, 2.5)

	if not _player_node or not is_instance_valid(_player_node):
		return

	var player_pos: Vector2 = _player_node.global_position

	# 限制最多绘制100个敌人点，避免性能问题
	# 注意：min()/max() 全局函数返回 Variant，strict 模式下不可用；
	# 改用整数专用 mini()/maxi()，返回明确的 int 类型。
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
		# 使用玩家相对坐标，玩家始终位于小地图中心
		var minimap_pos = center + (pos - player_pos) * map_scale
		if minimap_pos.distance_to(center) > MINIMAP_SIZE.x / 2.0 - 3:
			continue
		var is_boss = enemy.is_in_group("boss")
		# BOSS绘制脉冲光环
		if is_boss:
			var pulse_radius = DOT_ENEMY_SIZE + 3.0 + sin(Time.get_ticks_msec() / 200.0) * 2.0
			draw_circle(minimap_pos, pulse_radius, Color(DOT_COLOR_BOSS.r, DOT_COLOR_BOSS.g, DOT_COLOR_BOSS.b, 0.3))
		var color = DOT_COLOR_BOSS if is_boss else DOT_COLOR_ENEMY
		draw_circle(minimap_pos, DOT_ENEMY_SIZE, color)
		idx += 1

	# 玩家始终位于小地图中心
	var player_map_pos = center
	draw_circle(player_map_pos, DOT_PLAYER_SIZE, DOT_COLOR_PLAYER)
	draw_circle(player_map_pos, DOT_PLAYER_SIZE + 2, Color(DOT_COLOR_PLAYER.r, DOT_COLOR_PLAYER.g, DOT_COLOR_PLAYER.b, 0.3))
