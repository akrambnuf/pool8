class_name PoolPhysics
extends RefCounted
## 2D physics for the table. Units are metres. The table plays on x in [0, W], y in [0, H].
## Pure logic: no nodes, so it can be tested headless.

const W := 2.54
const H := 1.27
const R := 0.0286
const POCKET_R := 0.06
const DECEL := 1.6          # rolling deceleration, m/s^2
const CUSHION_E := 0.75     # restitution against cushions
const BALL_E := 0.95        # restitution between balls
const MAX_SPEED := 5.5      # m/s
const STOP_V := 0.02
const STEP := 1.0 / 240.0
const CURVE_DECAY := 0.8    # how fast side-spin curve fades, per second
const SIDE_CURVE := 0.35    # rad/s of curve per unit of side spin
const TOP_KICK := 0.6       # m/s of follow/draw kick per unit of top/back spin
const RACK_ORDER := [1, 9, 2, 10, 8, 3, 11, 7, 14, 4, 12, 15, 5, 13, 6]

const POCKETS := [
	Vector2(0, 0), Vector2(W * 0.5, 0), Vector2(W, 0),
	Vector2(0, H), Vector2(W * 0.5, H), Vector2(W, H),
]


static func make_ball(id: int, pos: Vector2) -> Dictionary:
	return {"id": id, "p": pos, "v": Vector2.ZERO, "alive": true, "curve": 0.0, "top": 0.0, "dir": Vector2.ZERO, "hit_once": false, "pocket": -1}


static func rack() -> Array:
	var balls := [make_ball(0, Vector2(W * 0.25, H * 0.5))]
	var apex := Vector2(W * 0.7, H * 0.5)
	var idx := 0
	for row in range(5):
		for k in range(row + 1):
			var x := apex.x + row * (2.0 * R * 0.866 * 1.002)
			var y := apex.y + (k - row * 0.5) * (2.0 * R * 1.002)
			balls.append(make_ball(RACK_ORDER[idx], Vector2(x, y)))
			idx += 1
	return balls


static func find(balls: Array, id: int) -> Dictionary:
	for b in balls:
		if b.id == id:
			return b
	return {}


## Applies a shot to the cue ball. dir is any non-zero vector; side and top are in [-1, 1].
static func strike(cue: Dictionary, dir: Vector2, speed: float, side: float, top: float) -> void:
	var d := dir.normalized()
	cue.v = d * clampf(speed, 0.0, MAX_SPEED)
	cue.dir = d
	cue.curve = side * SIDE_CURVE * clampf(speed / MAX_SPEED, 0.0, 1.0)
	cue.top = clampf(top, -1.0, 1.0)
	cue.hit_once = false


static func is_moving(balls: Array) -> bool:
	for b in balls:
		if b.alive and b.v.length() > 0.0:
			return true
	return false


## Advances the simulation by dt seconds in fixed sub-steps. Appends events to `events`:
## {"type": "ball", "a": id, "b": id}, {"type": "pocket", "id": id, "pocket": index},
## {"type": "cushion", "id": id}.
static func advance(balls: Array, dt: float, events: Array) -> void:
	var t := 0.0
	while t < dt:
		var h := minf(STEP, dt - t)
		_step(balls, h, events)
		t += h


static func _step(balls: Array, dt: float, events: Array) -> void:
	for b in balls:
		if not b.alive:
			continue
		# Side spin bends the path, and the bend fades out.
		if b.curve != 0.0 and b.v.length() > 0.0:
			b.v = b.v.rotated(b.curve * dt)
			b.curve *= maxf(0.0, 1.0 - CURVE_DECAY * dt)
		# Rolling friction.
		var sp: float = b.v.length()
		if sp > 0.0:
			var ns := sp - DECEL * dt
			if ns < STOP_V:
				b.v = Vector2.ZERO
				b.curve = 0.0
			else:
				b.v *= ns / sp
		b.p += b.v * dt

	for b in balls:
		if not b.alive:
			continue
		for i in range(POCKETS.size()):
			if b.p.distance_to(POCKETS[i]) < POCKET_R:
				b.alive = false
				b.pocket = i
				b.v = Vector2.ZERO
				b.curve = 0.0
				events.append({"type": "pocket", "id": b.id, "pocket": i})
				break

	for b in balls:
		if not b.alive:
			continue
		var hit := false
		if b.p.x < R:
			b.p.x = R; b.v.x = -b.v.x * CUSHION_E; hit = true
		elif b.p.x > W - R:
			b.p.x = W - R; b.v.x = -b.v.x * CUSHION_E; hit = true
		if b.p.y < R:
			b.p.y = R; b.v.y = -b.v.y * CUSHION_E; hit = true
		elif b.p.y > H - R:
			b.p.y = H - R; b.v.y = -b.v.y * CUSHION_E; hit = true
		if hit:
			events.append({"type": "cushion", "id": b.id})

	for i in range(balls.size()):
		var a: Dictionary = balls[i]
		if not a.alive:
			continue
		for j in range(i + 1, balls.size()):
			var c: Dictionary = balls[j]
			if not c.alive:
				continue
			var delta: Vector2 = c.p - a.p
			var d := delta.length()
			if d <= 0.0 or d >= 2.0 * R:
				continue
			var n := delta / d
			var overlap := 2.0 * R - d
			a.p -= n * overlap * 0.5
			c.p += n * overlap * 0.5
			var closing: float = (a.v - c.v).dot(n)
			if closing <= 0.0:
				continue
			var j_imp: float = (a.v.dot(n) - c.v.dot(n)) * (1.0 + BALL_E) * 0.5
			a.v -= n * j_imp
			c.v += n * j_imp
			events.append({"type": "ball", "a": a.id, "b": c.id})
			_apply_cue_spin(a, c, n)
			_apply_cue_spin(c, a, -n)


## First contact of the cue ball: top spin carries it forward, back spin pulls it back.
static func _apply_cue_spin(cue: Dictionary, _other: Dictionary, _n: Vector2) -> void:
	if cue.id != 0 or cue.hit_once:
		return
	cue.hit_once = true
	if cue.top != 0.0 and cue.dir != Vector2.ZERO:
		cue.v += cue.dir * cue.top * TOP_KICK
