# DestructibleCrate - 地图可破坏补给宝箱（草原木箱 / 地牢石瓮 / 水晶晶簇）
# 可被投射物打爆，也可被玩家贴近直接撞碎，必掉补给道具（红心/护盾/金币/磁铁/随机Buff）
class_name DestructibleCrate
extends StaticBody2D

var max_hp: float = 24.0
var current_hp: float = 24.0
var map_theme: String = "grassland"
var _broken: bool = false
var _sprite: Sprite2D
var _glow: Sprite2D
static var _tex_crate: Texture2D = null


func _ready() -> void:
	current_hp = max_hp
	add_to_group("crate")
	collision_layer = 2   # enemy 层以便被投射物命中（但不加入 enemy 组，避免抢占自动索敌和计数）
	collision_mask = 0
	_build_visuals()


func _build_visuals() -> void:
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(32, 32)
	shape.shape = rect
	add_child(shape)

	var tint := Color(1.0, 1.0, 1.0)
	var glow_col := Color(1.0, 0.85, 0.35)
	if map_theme == "dungeon":
		tint = Color(0.92, 0.86, 1.0)
		glow_col = Color(0.95, 0.65, 0.28)
	elif map_theme == "crystal_cave":
		tint = Color(0.75, 0.94, 1.0)
		glow_col = Color(0.45, 0.88, 1.0)

	_glow = VFX.make_glow(glow_col, 58.0, 0.42)
	add_child(_glow)

	if not _tex_crate and ResourceLoader.exists("res://assets/sprites/map/crate_chest.png"):
		_tex_crate = load("res://assets/sprites/map/crate_chest.png")

	_sprite = Sprite2D.new()
	if _tex_crate:
		_sprite.texture = _tex_crate
		var scl := 44.0 / maxf(1.0, float(_tex_crate.get_width()))
		_sprite.scale = Vector2(scl, scl)
		_sprite.modulate = tint
	add_child(_sprite)


func _process(_delta: float) -> void:
	if _broken or GameState.is_paused or GameState.is_game_over:
		return
	# 玩家贴近直接踢碎（手机端走过顺手吃补给，非常顺手）
	var players := GameState.get_cached_group("player")
	if players.size() > 0 and is_instance_valid(players[0]):
		if global_position.distance_squared_to(players[0].global_position) < 1024.0:  # 32px^2
			_break_crate()


func take_damage(amount: float, _is_crit: bool = false) -> void:
	if _broken:
		return
	current_hp -= amount
	if _sprite:
		var orig_col := _sprite.modulate
		_sprite.modulate = Color(2.2, 2.2, 2.2)
		var t := create_tween()
		t.tween_property(_sprite, "modulate", orig_col, 0.08)
	if current_hp <= 0.0:
		_break_crate()


func _break_crate() -> void:
	if _broken:
		return
	_broken = true
	remove_from_group("crate")
	VFX.spawn_kill_burst(global_position, Color(1.0, 0.88, 0.35), 8)
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sfx_pickup()

	var spawner = get_tree().get_first_node_in_group("spawner")
	if spawner and spawner.has_method("spawn_pickup"):
		var roll := GameState.rng.randf()
		if roll < 0.30:
			spawner.spawn_pickup(global_position, "heal", 0, 0)
		elif roll < 0.55:
			spawner.spawn_pickup(global_position, "shield", 0, 0)
		elif roll < 0.80:
			spawner.spawn_pickup(global_position, "gold", 0, 15 + GameState.rng.randi() % 16)
		elif roll < 0.90:
			spawner.spawn_pickup(global_position, "magnet", 0, 0)
		else:
			var buffs := ["buff_damage", "buff_speed", "buff_exp"]
			spawner.spawn_pickup(global_position, buffs[GameState.rng.randi() % buffs.size()], 0, 0)
	queue_free()
