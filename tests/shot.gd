extends SceneTree
## Takes screenshots of the menu, the table and an aiming frame. Needs a display (xvfb).
## Run with: godot --rendering-method gl_compatibility --path . -s res://tests/shot.gd

const OUT := "/tmp/p8shots"


func _init() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	var game = scene.instantiate()
	root.add_child(game)
	call_deferred("_run", game)


func _save(name: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(OUT + "/" + name + ".png")
	print("saved ", name)


func _run(game) -> void:
	for i in range(8):
		await process_frame
	_save("menu")
	game._on_play()
	for i in range(6):
		await process_frame
	_save("table")
	game.dragging = true
	game.pull_vec = Vector3(-0.22, 0, 0.04)
	game._update_aim()
	for i in range(4):
		await process_frame
	_save("aim")
	quit(0)
