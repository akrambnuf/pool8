extends SceneTree
## Headless checks for the physics and the rules. Run with:
##   godot --headless --path . -s res://tests/test_physics.gd

var fails: Array = []
var passes := 0


func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
	else:
		fails.append(name)
		print("FAIL: ", name)


func settle(balls: Array, events: Array, max_seconds: float = 40.0) -> float:
	var t := 0.0
	while PoolPhysics.is_moving(balls) and t < max_seconds:
		PoolPhysics.advance(balls, 1.0 / 60.0, events)
		t += 1.0 / 60.0
	return t


func _init() -> void:
	var P := PoolPhysics

	# 1. Rack: 16 balls, unique ids 0..15, no overlaps.
	var rack: Array = P.rack()
	check(rack.size() == 16, "rack has 16 balls")
	var ids := {}
	for b in rack:
		ids[b.id] = true
	check(ids.size() == 16, "rack ids unique")
	var overlap := false
	for i in range(rack.size()):
		for j in range(i + 1, rack.size()):
			if rack[i].p.distance_to(rack[j].p) < 2.0 * P.R - 1e-6:
				overlap = true
	check(not overlap, "rack has no overlapping balls")
	check(P.find(rack, 8).p.distance_to(Vector2(P.W * 0.7, P.H * 0.5) + Vector2(2.0 * P.R * 0.866 * 1.002 * 2, 0)) < 0.01, "8-ball sits in the middle of row three")

	# 2. Head-on collision: cue stops, target takes the speed (equal masses, near-elastic).
	var balls: Array = [P.make_ball(0, Vector2(0.5, 0.6)), P.make_ball(1, Vector2(1.0, 0.6))]
	var ev: Array = []
	P.strike(balls[0], Vector2(1, 0), 2.0, 0.0, 0.0)
	var t := 0.0
	var contact_v := 0.0
	while t < 2.0:
		var before := ev.size()
		P.advance(balls, 1.0 / 240.0, ev)
		t += 1.0 / 240.0
		if contact_v == 0.0 and ev.size() > before:
			contact_v = balls[1].v.x
	check(contact_v > 1.5, "target ball receives most of the cue speed at contact")
	check(absf(balls[0].v.x) < 0.2, "cue ball almost stops after a head-on hit")
	check(ev.any(func(e): return e.type == "ball"), "ball contact event is reported")

	# 3. Rolling friction: a moving ball comes to rest.
	balls = [P.make_ball(0, Vector2(0.4, 0.6))]
	ev = []
	P.strike(balls[0], Vector2(1, 0), 4.0, 0.0, 0.0)
	var rest_t := settle(balls, ev)
	check(not PoolPhysics.is_moving(balls), "ball comes to rest")
	check(rest_t < 10.0, "ball stops within 10 s at full power")

	# 4. Walls: a fast ball bounces and never leaves the table.
	balls = [P.make_ball(0, Vector2(1.27, 0.6))]
	ev = []
	P.strike(balls[0], Vector2(0.3, -1.0), 5.0, 0.0, 0.0)
	var inside := true
	var cushions := 0
	for k in range(3000):
		P.advance(balls, 1.0 / 240.0, ev)
		var p: Vector2 = balls[0].p
		if balls[0].alive and (p.x < P.R - 1e-6 or p.x > P.W - P.R + 1e-6 or p.y < P.R - 1e-6 or p.y > P.H - P.R + 1e-6):
			inside = false
	cushions = ev.filter(func(e): return e.type == "cushion").size()
	check(inside, "ball stays inside the cushions")
	check(cushions > 0, "cushion bounce events are reported")

	# 5. Pocket: a ball rolled straight into the corner pocket (0,0) is taken.
	balls = [P.make_ball(0, Vector2(0.3, 0.3))]
	ev = []
	P.strike(balls[0], Vector2(-1, -1), 3.0, 0.0, 0.0)
	settle(balls, ev)
	check(not balls[0].alive and balls[0].pocket == 0, "ball rolled into corner pocket is taken")

	# 6. Side spin: the ball curves when it has side spin, and not without it.
	var straight: Array = [P.make_ball(0, Vector2(0.3, 0.6))]
	P.strike(straight[0], Vector2(1, 0), 3.0, 0.0, 0.0)
	var curved: Array = [P.make_ball(0, Vector2(0.3, 0.6))]
	P.strike(curved[0], Vector2(1, 0), 3.0, 1.0, 0.0)
	var e2: Array = []
	for k in range(60):
		P.advance(straight, 1.0 / 60.0, e2)
		P.advance(curved, 1.0 / 60.0, e2)
	check(straight[0].v.length() > 0.5 and absf(straight[0].v.angle()) < 0.001, "no side spin keeps the line")
	check(curved[0].v.length() > 0.5 and absf(curved[0].v.angle()) > 0.02, "side spin bends the path")

	# 7. Rules: opening break, pocketing a solid gives the group to player 1 and keeps the turn.
	var rules := PoolRules.new()
	balls = P.rack()
	rules.resolve([1], 1, false, balls)
	check(rules.groups[0] == "solid" and rules.groups[1] == "stripe", "first solid pocketed assigns solids to player 1")
	check(rules.current == 0, "legal pocket keeps the turn")
	check(rules.fouls == [0, 0], "no foul on a legal pocket")

	# 8. Scratch: the cue ball goes in, the turn passes and ball in hand is given.
	rules.reset()
	balls = P.rack()
	rules.resolve([], 1, true, balls)
	check(rules.current == 1, "scratch passes the turn")
	check(rules.ball_in_hand, "scratch gives the opponent ball in hand")
	check(rules.fouls[0] == 1, "scratch counts as a foul")

	# 9. Hitting nothing is a foul.
	rules.reset()
	balls = P.rack()
	rules.resolve([], -1, false, balls)
	check(rules.fouls[0] == 1 and rules.current == 1, "no contact is a foul")

	# 10. Hitting the wrong group first is a foul.
	rules.reset()
	rules.groups = ["solid", "stripe"]
	balls = P.rack()
	rules.resolve([], 9, false, balls)
	check(rules.fouls[0] == 1, "first contact from the other group is a foul")

	# 11. 8-ball early loses, 8-ball after the group is cleared wins.
	rules.reset()
	rules.groups = ["solid", "stripe"]
	balls = P.rack()
	rules.resolve([8], 1, false, balls)
	check(rules.winner == 1, "8-ball pocketed early loses")

	rules.reset()
	rules.groups = ["solid", "stripe"]
	balls = P.rack()
	for b in balls:
		if PoolRules.group_of(b.id) == "solid":
			b.alive = false
	rules.resolve([8], 8, false, balls)
	check(rules.winner == 0, "8-ball after clearing the group wins")

	# 12. 8-ball together with the cue ball loses.
	rules.reset()
	rules.groups = ["solid", "stripe"]
	balls = P.rack()
	for b in balls:
		if PoolRules.group_of(b.id) == "solid":
			b.alive = false
	rules.resolve([8], 8, true, balls)
	check(rules.winner == 1, "8-ball with the cue ball loses")

	print("passes: ", passes, "  fails: ", fails.size())
	if fails.size() > 0:
		quit(1)
	else:
		print("physics and rules OK")
		quit(0)
