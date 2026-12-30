# Projectile - 通用投射物
class_name Projectile
extends Area2D

var direction: Vector2 = Vector2.RIGHT
var speed: float = 400.0
var damage: float = 10.0
var penetration: int = 0
var remaining_pen: int = 0
var lifetime: float = 3.0
var _time_alive: float = 0.0
var enable_split: bool = false
var _split_consumed: bool = false
var crit_chance: float = 0.0
var crit_mult: float = 1.5
var lifesteal: float = 0.0
var _consumed: bool = false
var _hit_enemies: Dictionary = {}  # {int(instance_id): true} 防止穿透弹重复命中同一敌人

@onready var sprite: Sprite2D = $Sprite2D
@onready var collision_shape: CollisionShape2D = $CollisionShape2D
var _glow: Sprite2D = null


func _ready() -> void:
	remaining_pen = penetration
	body_entered.connect(_on_body_entered)
	_glow = VFX.make_glow(Color.WHITE, 26.0, 0.5)
	add_child(_glow)


func activate() -> void:
	# 注意：不在此处覆盖 sprite/glow 的 modulate 与 scale，保留发射武器刚设置的颜色和缩放
	_time_alive = 0.0
	remaining_pen = maxi(1, penetration + 1) if penetration >= 0 else 1
	_consumed = false
	_hit_enemies.clear()
	set_process(true)
	visible = true
	if sprite:
		sprite.visible = true
		sprite.rotation = direction.angle()
	if collision_shape:
		collision_shape.set_deferred("disabled", false)
	if _glow:
		_glow.visible = true


func _process(delta: float) -> void:
	_time_alive += delta
	if _time_alive > lifetime:
		_deactivate()
		return

	global_position += direction * speed * delta
	if sprite:
		sprite.rotation = direction.angle()

	var cam = get_viewport().get_camera_2d()
	if cam:
		var cam_pos = cam.global_position
		var view_size = get_viewport().get_visible_rect().size
		var bounds = Rect2(cam_pos - view_size * 0.6, view_size * 1.2)
		if not bounds.has_point(global_position):
			_deactivate()


func _on_body_entered(body: Node2D) -> void:
	if _consumed:
		return
	# 撞击障碍物（layer 4 = obstacle）直接回收，子弹不穿石头
	if body.is_in_group("obstacle") or (body is CollisionObject2D and (body.collision_layer & 8) != 0):
		VFX.spawn_hit_flash(global_position)
		_deactivate()
		return
	if not body.is_in_group("enemy") and not body.is_in_group("crate"):
		return
	var bid := body.get_instance_id()
	if _hit_enemies.has(bid):
		return
	_hit_enemies[bid] = true
	# 先造成伤害，再检查穿透是否耗尽
	if body.has_method("take_damage"):
		var is_crit = randf() < crit_chance
		var final_dmg = damage
		if is_crit:
			final_dmg *= crit_mult
		body.take_damage(final_dmg, is_crit)
		EventBus.damage_number_requested.emit(body.global_position + Vector2(0, -32), final_dmg, is_crit, 0)

		if lifesteal > 0:
			var p = _get_player()
			if p and p.has_method("heal"):
				p.heal(final_dmg * lifesteal)

		if body.has_method("apply_knockback"):
			body.apply_knockback(direction * 100)

	# 穿透递减，耗尽则销毁
	remaining_pen -= 1
	if remaining_pen <= 0:
		_deactivate()


func _get_player() -> Node2D:
	var players = GameState.get_cached_group("player")
	if players.size() > 0:
		return players[0]
	return null


func _deactivate() -> void:
	if _consumed:
		return
	_consumed = true
	_hit_enemies.clear()
	# 回池前重置外观与词条属性，避免下次复用串台污染其他武器
	enable_split = false
	_split_consumed = false
	crit_chance = 0.0
	crit_mult = 1.5
	lifesteal = 0.0
	penetration = 0
	set_process(false)
	visible = false
	if sprite:
		sprite.modulate = Color.WHITE
		sprite.scale = Vector2.ONE
	if collision_shape:
		collision_shape.set_deferred("disabled", true)
	if _glow:
		_glow.visible = false
		_glow.modulate = Color(1.0, 1.0, 1.0, 0.5)
		_glow.scale = Vector2.ONE * (26.0 / 64.0)
	var pool = get_parent()
	if pool and pool.has_method("release"):
		pool.release(self)
	else:
		queue_free()


func set_projectile_color(col: Color) -> void:
	if sprite:
		sprite.modulate = col
	if _glow:
		_glow.modulate = Color(col.r, col.g, col.b, 0.5)


func set_projectile_scale(scl: float) -> void:
	if sprite:
		sprite.scale = Vector2(scl, scl)
	if _glow:
		_glow.scale = Vector2.ONE * (26.0 / 64.0) * scl
