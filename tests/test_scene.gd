extends SceneTree
## Headless smoke test of the scene: builds the game, plays a shot, checks the flow.
## Run with: godot --headless --path . -s res://tests/test_scene.gd

var fails: Array = []
const MAIN = preload("res://scripts/main.gd")


func check(cond: bool, name: String) -> void:
	if not cond:
		fails.append(name)
		print("FAIL: ", name)


func _init() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	root.add_child(game)
	call_deferred("_run", game)


func _run(game) -> void:
	await process_frame
	check(game.state == MAIN.State.MENU, "starts on the menu")
	check(game.balls.size() == 16, "16 balls created")
	check(game.nodes.size() == 16, "16 ball nodes created")

	game._on_play()
	check(game.state == MAIN.State.AIM, "play starts aiming")

	# Drag a shot: press on the cue ball, pull back, release.
	var cue = PoolPhysics.find(game.balls, 0)
	game.pull_start = Vector3.ZERO
	game.dragging = true
	game.pull_vec = Vector3(-0.4, 0, 0.0)
	game._update_aim()
	check(game.stick.visible, "stick is shown while aiming")
	game.dragging = false
	game._take_shot()
	check(game.state == MAIN.State.MOVING, "release starts the shot")

	var frames := 0
	while game.state == MAIN.State.MOVING and frames < 60 * 40:
		await process_frame
		frames += 1
	check(game.state != MAIN.State.MOVING, "shot ends")
	check(game.rules.shots[0] == 1 or game.rules.shots[1] == 1, "a shot is counted")
	check(game.rules.message != "خطأ: لم تُصب أي كرة", "the cue ball reaches the rack")
	print("shot finished after ", frames, " frames; message: ", game.rules.message)

	# Pause and resume keeps the state.
	game._on_pause()
	check(game.state == MAIN.State.PAUSED, "pause works")
	game._on_resume()
	check(game.state != MAIN.State.PAUSED, "resume works")

	# Scratch path: put the cue ball in a pocket and check ball in hand.
	game.rules.reset()
	game.balls = PoolPhysics.rack()
	game._build_balls()
	game.state = MAIN.State.MOVING
	game.shot_events.clear()
	game.pocketed_list = [0]
	game.cue_pocketed = true
	PoolPhysics.find(game.balls, 0).alive = false
	game.first_hit = 1
	game._end_shot()
	check(game.state == MAIN.State.PLACING, "scratch goes to placing")
	check(PoolPhysics.find(game.balls, 0).alive, "cue ball is back on the table for placement")

	# Placement on a free spot works, on a ball it does not.
	game._try_place(game._to3(Vector2(0.5, 0.6)))
	check(game.state == MAIN.State.AIM, "placement on an empty spot works")
	game.state = MAIN.State.PLACING
	game._try_place(game._to3(PoolPhysics.find(game.balls, 1).p))
	check(game.state == MAIN.State.PLACING, "placement on a ball is refused")

	print("scene checks done, fails: ", fails.size())
	quit(1 if fails.size() > 0 else 0)
