extends Node3D
## Pool 8 Local: scene, input, UI and game flow. Physics lives in PoolPhysics, rules in PoolRules.

enum State { MENU, AIM, MOVING, PLACING, OVER, PAUSED }

const PULL_FULL := 0.45        # metres of pull for full power
const PULL_MIN := 0.02
const STICK_LEN := 1.4
const FELT := Color("15603a")
const WOOD := Color("4a2a12")
const RUBBER := Color("0c4a26")

const BALL_COLORS := {
	1: Color("f5c518"), 2: Color("1f4fd1"), 3: Color("d62828"), 4: Color("5b2a86"),
	5: Color("ff7a00"), 6: Color("0f8a3c"), 7: Color("7a1f1f"), 8: Color("111111"),
}

var state := State.MENU
var balls: Array = []
var nodes := {}                 # id -> Node3D
var rules := PoolRules.new()
var sound_on := true
var quality_high := true
var sun: DirectionalLight3D
var quality_btn: Button
var quality_menu_btn: Button
const SETTINGS_PATH := "user://settings.cfg"
var sfx := {}
var player_names := ["اللاعب 1", "اللاعب 2"]

var camera: Camera3D
var stick: Node3D
var aim_mesh: ImmediateMesh
var ghost: Node3D
var pull_start := Vector3.ZERO
var pull_vec := Vector3.ZERO    # world-space pull vector (finger movement from the press point)
var dragging := false
var spin := Vector2.ZERO        # x: side (-1 left, 1 right), y: top (1 top, -1 back)
var shot_events: Array = []
var pocketed_list: Array = []
var first_hit := -1
var cue_pocketed := false
var last_cushion_t := 0.0
var time_now := 0.0

var ui: CanvasLayer
var hud: Control
var menu_panel: Control
var pause_panel: Control
var over_panel: Control
var turn_label: Label
var p1_label: Label
var p2_label: Label
var msg_label: Label
var over_label: Label
var name1_edit: LineEdit
var name2_edit: LineEdit
var sound_check: CheckButton
var pause_sound_btn: Button
var spin_pad: Control
var resume_state := State.AIM
var spin_drag := false
var sink_tweens := {}


func _ready() -> void:
	randomize()
	_load_settings()
	_build_world()
	_build_sounds()
	_build_ui()
	_apply_quality()
	balls = PoolPhysics.rack()
	_build_balls()
	_show_menu()


# ---------------------------------------------------------------- world

func _build_world() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0b1210")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.75)
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-72, 25, 0)
	sun.light_energy = 0.55
	sun.shadow_enabled = true
	add_child(sun)

	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 1.6, 0)
	lamp.light_energy = 0.5
	lamp.omni_range = 6.0
	lamp.shadow_enabled = false
	add_child(lamp)

	camera = Camera3D.new()
	camera.fov = 48.0
	add_child(camera)
	camera.position = Vector3(0, 3.1, 0.001)
	camera.look_at(Vector3.ZERO, Vector3.UP)

	# Felt
	_box(Vector3(PoolPhysics.W, 0.04, PoolPhysics.H), Vector3(0, -0.02, 0), FELT, 0.95)
	# Rubber cushions just inside the rails
	_box(Vector3(PoolPhysics.W + 0.02, 0.012, 0.05), Vector3(0, 0.0, PoolPhysics.H * 0.5 + 0.005), RUBBER, 0.8)
	_box(Vector3(PoolPhysics.W + 0.02, 0.012, 0.05), Vector3(0, 0.0, -PoolPhysics.H * 0.5 - 0.005), RUBBER, 0.8)
	_box(Vector3(0.05, 0.012, PoolPhysics.H + 0.02), Vector3(PoolPhysics.W * 0.5 + 0.005, 0.0, 0), RUBBER, 0.8)
	_box(Vector3(0.05, 0.012, PoolPhysics.H + 0.02), Vector3(-PoolPhysics.W * 0.5 - 0.005, 0.0, 0), RUBBER, 0.8)
	# Wood frame
	var fz := PoolPhysics.H * 0.5 + 0.075
	var fx := PoolPhysics.W * 0.5 + 0.075
	_box(Vector3(PoolPhysics.W + 0.3, 0.07, 0.15), Vector3(0, 0.0, fz), WOOD, 0.35)
	_box(Vector3(PoolPhysics.W + 0.3, 0.07, 0.15), Vector3(0, 0.0, -fz), WOOD, 0.35)
	_box(Vector3(0.15, 0.07, PoolPhysics.H + 0.3), Vector3(fx, 0.0, 0), WOOD, 0.35)
	_box(Vector3(0.15, 0.07, PoolPhysics.H + 0.3), Vector3(-fx, 0.0, 0), WOOD, 0.35)
	# Pockets
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color("050505")
	pm.roughness = 1.0
	for p in PoolPhysics.POCKETS:
		var m := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = PoolPhysics.POCKET_R
		cyl.bottom_radius = PoolPhysics.POCKET_R
		cyl.height = 0.01
		m.mesh = cyl
		m.material_override = pm
		m.position = _to3(p) + Vector3(0, 0.002, 0)
		add_child(m)

	# Cue stick (mesh axis rotated onto Z so look_at can aim it)
	stick = Node3D.new()
	add_child(stick)
	var sm := MeshInstance3D.new()
	var scyl := CylinderMesh.new()
	scyl.top_radius = 0.006
	scyl.bottom_radius = 0.018
	scyl.height = STICK_LEN
	sm.mesh = scyl
	sm.rotation.x = PI * 0.5
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("c89b5a")
	wood.roughness = 0.5
	sm.material_override = wood
	stick.add_child(sm)

	# Aim line
	aim_mesh = ImmediateMesh.new()
	var line := MeshInstance3D.new()
	line.mesh = aim_mesh
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.vertex_color_use_as_albedo = true
	lm.no_depth_test = true
	line.material_override = lm
	add_child(line)

	# Ghost cue ball shown during ball-in-hand placement
	ghost = Node3D.new()
	add_child(ghost)
	var gm := MeshInstance3D.new()
	var gs := SphereMesh.new()
	gs.radius = PoolPhysics.R
	gs.height = PoolPhysics.R * 2.0
	gm.mesh = gs
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(1, 1, 1, 0.45)
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.material_override = gmat
	ghost.add_child(gm)
	ghost.visible = false


func _box(size: Vector3, pos: Vector3, color: Color, rough: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = rough
	m.material_override = mat
	m.position = pos
	add_child(m)
	return m


func _to3(p: Vector2) -> Vector3:
	return Vector3(p.x - PoolPhysics.W * 0.5, PoolPhysics.R, p.y - PoolPhysics.H * 0.5)


func _to2(w: Vector3) -> Vector2:
	return Vector2(w.x + PoolPhysics.W * 0.5, w.z + PoolPhysics.H * 0.5)


func _build_balls() -> void:
	for id in sink_tweens:
		sink_tweens[id].kill()
	sink_tweens.clear()
	for id in nodes:
		nodes[id].queue_free()
	nodes.clear()
	for b in balls:
		var root := Node3D.new()
		add_child(root)
		var base := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = PoolPhysics.R
		sphere.height = PoolPhysics.R * 2.0
		sphere.radial_segments = 32
		sphere.rings = 16
		base.mesh = sphere
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color.WHITE if b.id == 0 or b.id > 8 else BALL_COLORS[b.id]
		mat.roughness = 0.12
		mat.metallic = 0.0
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.7
		base.material_override = mat
		root.add_child(base)
		if b.id > 8:
			# Stripe: a coloured band around the equator
			var band := MeshInstance3D.new()
			var bc := CylinderMesh.new()
			bc.top_radius = PoolPhysics.R * 1.001
			bc.bottom_radius = PoolPhysics.R * 1.001
			bc.height = PoolPhysics.R * 1.1
			band.mesh = bc
			var bm := StandardMaterial3D.new()
			bm.albedo_color = BALL_COLORS[b.id - 8]
			bm.roughness = 0.12
			bm.clearcoat_enabled = true
			band.material_override = bm
			root.add_child(band)
		if b.id != 0:
			# White number disc and the number
			var disc := MeshInstance3D.new()
			var dc := CylinderMesh.new()
			dc.top_radius = PoolPhysics.R * 0.42
			dc.bottom_radius = PoolPhysics.R * 0.42
			dc.height = PoolPhysics.R * 0.03
			disc.mesh = dc
			disc.position = Vector3(0, PoolPhysics.R * 0.92, 0)
			var dm := StandardMaterial3D.new()
			dm.albedo_color = Color.WHITE
			dm.roughness = 0.5
			disc.material_override = dm
			root.add_child(disc)
			var lab := Label3D.new()
			lab.text = str(b.id)
			lab.font_size = 64
			lab.pixel_size = 0.00028
			lab.modulate = Color.BLACK
			lab.outline_size = 0
			lab.rotation_degrees = Vector3(-90, 0, 0)
			lab.position = Vector3(0, PoolPhysics.R * 0.96, 0)
			root.add_child(lab)
		nodes[b.id] = root
	_sync_nodes()


func _sync_nodes() -> void:
	for b in balls:
		var n: Node3D = nodes[b.id]
		if b.alive:
			if sink_tweens.has(b.id):
				sink_tweens[b.id].kill()
				sink_tweens.erase(b.id)
			n.visible = true
			n.position = _to3(b.p)
			n.scale = Vector3.ONE
		elif not sink_tweens.has(b.id):
			n.visible = false


# ---------------------------------------------------------------- sound

func _build_sounds() -> void:
	sfx["click"] = _player(PoolSounds.click())
	sfx["pocket"] = _player(PoolSounds.pocket())
	sfx["cushion"] = _player(PoolSounds.cushion())
	sfx["tick"] = _player(PoolSounds.tick())


func _player(stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = -4.0
	add_child(p)
	return p


func _play(name: String) -> void:
	if sound_on and sfx.has(name):
		sfx[name].play()


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		sound_on = cfg.get_value("audio", "on", true)
		quality_high = cfg.get_value("graphics", "high", true)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "on", sound_on)
	cfg.set_value("graphics", "high", quality_high)
	cfg.save(SETTINGS_PATH)


func _apply_quality() -> void:
	if sun:
		sun.shadow_enabled = quality_high
	get_viewport().msaa_3d = Viewport.MSAA_2X if quality_high else Viewport.MSAA_DISABLED
	var label := "الجودة: " + ("عالية" if quality_high else "منخفضة")
	if quality_btn:
		quality_btn.text = label
	if quality_menu_btn:
		quality_menu_btn.text = label


func _toggle_quality() -> void:
	quality_high = not quality_high
	_apply_quality()
	_save_settings()


func _set_sound(on: bool) -> void:
	sound_on = on
	_save_settings()
	if sound_check:
		sound_check.set_pressed_no_signal(on)
	if pause_sound_btn:
		pause_sound_btn.text = "الصوت: " + ("تشغيل" if on else "إيقاف")


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)

	hud = Control.new()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(hud)

	turn_label = _label(hud, 28, HORIZONTAL_ALIGNMENT_CENTER)
	_place(turn_label, 0.5, 0.5, 0.0, 0.0, -400, 14, 400, 56)
	p1_label = _label(hud, 20, HORIZONTAL_ALIGNMENT_LEFT)
	_place(p1_label, 0.0, 0.0, 0.0, 0.0, 20, 14, 420, 110)
	p2_label = _label(hud, 20, HORIZONTAL_ALIGNMENT_RIGHT)
	_place(p2_label, 1.0, 1.0, 0.0, 0.0, -420, 14, -20, 110)
	msg_label = _label(hud, 22, HORIZONTAL_ALIGNMENT_CENTER)
	_place(msg_label, 0.0, 1.0, 1.0, 1.0, 120, -80, -120, -24)

	var pause_btn := _button("إيقاف مؤقت", Vector2(170, 56))
	_place(pause_btn, 1.0, 1.0, 0.0, 0.0, -190, 130, -20, 186)
	pause_btn.pressed.connect(_on_pause)
	hud.add_child(pause_btn)

	spin_pad = Control.new()
	spin_pad.custom_minimum_size = Vector2(130, 130)
	_place(spin_pad, 1.0, 1.0, 1.0, 1.0, -150, -170, -20, -40)
	spin_pad.mouse_filter = Control.MOUSE_FILTER_STOP
	spin_pad.gui_input.connect(_on_spin_input)
	spin_pad.draw.connect(_draw_spin_pad)
	hud.add_child(spin_pad)

	# Menu
	menu_panel = _panel()
	ui.add_child(menu_panel)
	var mbox := _vbox(menu_panel, 16)
	_label(mbox, 44, HORIZONTAL_ALIGNMENT_CENTER).text = "بلياردو 8 محلي"
	name1_edit = LineEdit.new()
	name1_edit.placeholder_text = "اسم اللاعب الأول"
	name1_edit.custom_minimum_size = Vector2(360, 56)
	mbox.add_child(name1_edit)
	name2_edit = LineEdit.new()
	name2_edit.placeholder_text = "اسم اللاعب الثاني"
	name2_edit.custom_minimum_size = Vector2(360, 56)
	mbox.add_child(name2_edit)
	sound_check = CheckButton.new()
	sound_check.text = "الصوت"
	sound_check.button_pressed = sound_on
	sound_check.toggled.connect(func(on: bool): _set_sound(on))
	mbox.add_child(sound_check)
	quality_menu_btn = _button("الجودة: عالية", Vector2(360, 56))
	quality_menu_btn.pressed.connect(_toggle_quality)
	mbox.add_child(quality_menu_btn)
	var play_btn := _button("ابدأ اللعب", Vector2(360, 70))
	play_btn.pressed.connect(_on_play)
	mbox.add_child(play_btn)
	var how := _label(mbox, 18, HORIZONTAL_ALIGNMENT_CENTER)
	how.text = "اسحب على الطاولة للتصويب، ثم ارفع إصبعك للضرب"

	# Pause
	pause_panel = _panel()
	ui.add_child(pause_panel)
	var pbox := _vbox(pause_panel, 18)
	_label(pbox, 40, HORIZONTAL_ALIGNMENT_CENTER).text = "متوقف مؤقتًا"
	var resume_btn := _button("متابعة", Vector2(360, 66))
	resume_btn.pressed.connect(_on_resume)
	pbox.add_child(resume_btn)
	var restart_btn := _button("إعادة المباراة", Vector2(360, 66))
	restart_btn.pressed.connect(_on_new_game)
	pbox.add_child(restart_btn)
	pause_sound_btn = _button("الصوت: تشغيل", Vector2(360, 66))
	pause_sound_btn.pressed.connect(func(): _set_sound(not sound_on))
	pbox.add_child(pause_sound_btn)
	quality_btn = _button("الجودة: عالية", Vector2(360, 66))
	quality_btn.pressed.connect(_toggle_quality)
	pbox.add_child(quality_btn)
	var menu_btn := _button("القائمة الرئيسية", Vector2(360, 66))
	menu_btn.pressed.connect(_show_menu)
	pbox.add_child(menu_btn)

	# Game over
	over_panel = _panel()
	ui.add_child(over_panel)
	var obox := _vbox(over_panel, 18)
	over_label = _label(obox, 36, HORIZONTAL_ALIGNMENT_CENTER)
	over_label.custom_minimum_size = Vector2(700, 120)
	var again_btn := _button("مباراة جديدة", Vector2(360, 66))
	again_btn.pressed.connect(_on_new_game)
	obox.add_child(again_btn)
	var omenu_btn := _button("القائمة الرئيسية", Vector2(360, 66))
	omenu_btn.pressed.connect(_show_menu)
	obox.add_child(omenu_btn)


func _panel() -> Control:
	var c := ColorRect.new()
	c.color = Color(0.04, 0.08, 0.06, 1.0)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.visible = false
	return c


func _vbox(parent: Control, gap: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", gap)
	parent.add_child(box)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	return box


func _label(parent: Node, size: int, align: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


## Pins a control to a corner or edge with explicit offsets.
func _place(c: Control, al: float, ar: float, at: float, ab: float, left: float, top: float, right: float, bottom: float) -> void:
	c.anchor_left = al
	c.anchor_right = ar
	c.anchor_top = at
	c.anchor_bottom = ab
	c.offset_left = left
	c.offset_top = top
	c.offset_right = right
	c.offset_bottom = bottom


func _button(text: String, min_size: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.add_theme_font_size_override("font_size", 26)
	return b


func _hide_all_panels() -> void:
	menu_panel.visible = false
	pause_panel.visible = false
	over_panel.visible = false


func _show_menu() -> void:
	_hide_all_panels()
	menu_panel.visible = true
	hud.visible = false
	state = State.MENU
	_play("tick")


func _on_play() -> void:
	player_names[0] = name1_edit.text.strip_edges() if name1_edit.text.strip_edges() != "" else "اللاعب 1"
	player_names[1] = name2_edit.text.strip_edges() if name2_edit.text.strip_edges() != "" else "اللاعب 2"
	_on_new_game()


func _on_new_game() -> void:
	_hide_all_panels()
	hud.visible = true
	balls = PoolPhysics.rack()
	rules.reset()
	pocketed_list.clear()
	shot_events.clear()
	first_hit = -1
	cue_pocketed = false
	dragging = false
	spin = Vector2.ZERO
	_build_balls()
	state = State.AIM
	_update_hud("ابدأ الكسر")


func _on_pause() -> void:
	if state == State.MENU or state == State.OVER:
		return
	resume_state = state
	state = State.PAUSED
	dragging = false
	pause_panel.visible = true
	_set_sound(sound_on)


func _on_resume() -> void:
	pause_panel.visible = false
	state = resume_state
	_update_hud("")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		match state:
			State.PAUSED:
				_on_resume()
			State.AIM, State.MOVING, State.PLACING:
				_on_pause()
			State.OVER:
				_show_menu()
			State.MENU:
				get_tree().quit()


# ---------------------------------------------------------------- HUD

func _group_text(p: int) -> String:
	var g = rules.groups[p]
	if g == null:
		return "لم تُحدد"
	return "ملونة" if g == "solid" else "مخططة"


func _update_hud(extra: String) -> void:
	var me := rules.current
	turn_label.text = "دور " + player_names[me] + "  (" + _group_text(me) + ")"
	p1_label.text = _player_line(0)
	p2_label.text = _player_line(1)
	var msg := rules.message
	if extra != "":
		msg = extra
	if state == State.PLACING:
		msg = "ضع الكرة البيضاء ثم ارفع إصبعك"
	elif state == State.AIM and msg == "":
		msg = "اسحب للتصويب ثم ارفع إصبعك للضرب"
	msg_label.text = msg


func _player_line(p: int) -> String:
	var left := rules.left_for(p, balls)
	return "%s\nضربات: %d    أخطاء: %d\nالمتبقي: %d" % [player_names[p], rules.shots[p], rules.fouls[p], left]


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if state != State.AIM and state != State.PLACING:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var pw := _pointer_world(event.position)
		if event.pressed:
			if state == State.AIM:
				dragging = true
				pull_start = pw
				pull_vec = Vector3.ZERO
			else:
				_try_place(pw)
		else:
			if state == State.AIM and dragging:
				dragging = false
				_take_shot()
	elif event is InputEventMouseMotion:
		var pw := _pointer_world(event.position)
		if state == State.AIM and dragging:
			pull_vec = pw - pull_start
			_update_aim()
		elif state == State.PLACING:
			ghost.position = Vector3(clampf(pw.x, _lim_x(), -_lim_x()), PoolPhysics.R, clampf(pw.z, _lim_z(), -_lim_z()))
			ghost.visible = true


func _lim_x() -> float:
	return -PoolPhysics.W * 0.5 + PoolPhysics.R


func _lim_z() -> float:
	return -PoolPhysics.H * 0.5 + PoolPhysics.R


func _pointer_world(pos: Vector2) -> Vector3:
	var o := camera.project_ray_origin(pos)
	var d := camera.project_ray_normal(pos)
	if absf(d.y) < 0.0001:
		return Vector3.ZERO
	var t := (PoolPhysics.R - o.y) / d.y
	var p := o + d * t
	return Vector3(p.x, PoolPhysics.R, p.z)


func _on_spin_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		spin_drag = event.pressed
	elif not (event is InputEventMouseMotion and spin_drag):
		return
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		var local: Vector2 = event.position
		var half := spin_pad.size * 0.5
		var sx := clampf((local.x - half.x) / half.x, -1.0, 1.0)
		var sy := clampf(-(local.y - half.y) / half.y, -1.0, 1.0)
		spin = Vector2(sx, sy)
		spin_pad.queue_redraw()
		spin_pad.accept_event()


func _draw_spin_pad() -> void:
	var size := spin_pad.size
	var c := size * 0.5
	spin_pad.draw_circle(c, size.x * 0.5, Color(0.1, 0.1, 0.1, 0.7))
	spin_pad.draw_arc(c, size.x * 0.5 - 1.0, 0, TAU, 48, Color(0.9, 0.9, 0.9, 0.8), 2.0)
	spin_pad.draw_line(Vector2(c.x, 6), Vector2(c.x, size.y - 6), Color(1, 1, 1, 0.25), 1.0)
	spin_pad.draw_line(Vector2(6, c.y), Vector2(size.x - 6, c.y), Color(1, 1, 1, 0.25), 1.0)
	var dot := c + Vector2(spin.x, -spin.y) * (size.x * 0.4)
	spin_pad.draw_circle(dot, 7.0, Color("f5c518"))


func _try_place(pw: Vector3) -> void:
	var p := _to2(Vector3(
		clampf(pw.x, _lim_x(), -_lim_x()), PoolPhysics.R, clampf(pw.z, _lim_z(), -_lim_z())))
	if not _placement_ok(p):
		msg_label.text = "المكان غير صالح، جرّب مكانًا آخر"
		return
	var cue := PoolPhysics.find(balls, 0)
	cue.alive = true
	cue.p = p
	cue.v = Vector2.ZERO
	rules.ball_in_hand = false
	ghost.visible = false
	state = State.AIM
	_sync_nodes()
	_update_hud("")


func _placement_ok(p: Vector2) -> bool:
	if p.x < PoolPhysics.R or p.x > PoolPhysics.W - PoolPhysics.R:
		return false
	if p.y < PoolPhysics.R or p.y > PoolPhysics.H - PoolPhysics.R:
		return false
	for b in balls:
		if b.id != 0 and b.alive and b.p.distance_to(p) < 2.0 * PoolPhysics.R:
			return false
	return true


# ---------------------------------------------------------------- aiming

func _shot_vector() -> Vector2:
	# Shot goes opposite to the pull, like a real cue.
	var v := -pull_vec
	return Vector2(v.x, v.z)


func _power() -> float:
	return clampf(pull_vec.length() / PULL_FULL, 0.0, 1.0)


func _update_aim() -> void:
	var cue := PoolPhysics.find(balls, 0)
	aim_mesh.clear_surfaces()
	if pull_vec.length() < PULL_MIN:
		stick.visible = false
		return
	var dir2 := _shot_vector()
	if dir2 == Vector2.ZERO:
		return
	var dir3 := Vector3(dir2.x, 0, dir2.y).normalized()
	var cue3 := _to3(cue.p)
	# Stick sits behind the cue ball and pulls back with the power.
	var gap := 0.02 + _power() * 0.12
	var tip := cue3 - dir3 * (PoolPhysics.R + gap)
	var center := tip - dir3 * (STICK_LEN * 0.5)
	stick.visible = true
	stick.position = center
	stick.look_at(center + dir3, Vector3.UP)

	# Predicted path of the cue ball until it first touches a ball.
	var sim: Array = []
	for b in balls:
		sim.append(b.duplicate(true))
	var sc := PoolPhysics.find(sim, 0)
	PoolPhysics.strike(sc, dir2, _power() * PoolPhysics.MAX_SPEED, spin.x, spin.y)
	var path: Array = [cue.p]
	var target := Vector2.ZERO
	var has_target := false
	var t := 0.0
	var ev: Array = []
	while t < 1.4:
		ev.clear()
		PoolPhysics.advance(sim, 1.0 / 120.0, ev)
		t += 1.0 / 120.0
		path.append(sc.p)
		var hit := false
		for e in ev:
			if e.type == "ball" and (e.a == 0 or e.b == 0):
				hit = true
				var oid: int = e.b if e.a == 0 else e.a
				var ob := PoolPhysics.find(sim, oid)
				target = ob.p
				has_target = true
		if hit or not PoolPhysics.is_moving(sim):
			break
		if path.size() > 400:
			break

	aim_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in range(path.size()):
		var a := 0.85 * (1.0 - float(i) / float(path.size()))
		aim_mesh.surface_set_color(Color(1, 1, 1, a + 0.15))
		aim_mesh.surface_add_vertex(_to3(path[i]) + Vector3(0, 0.003, 0))
	aim_mesh.surface_end()

	if has_target:
		var from := _to3(target)
		var last: Vector2 = path[path.size() - 1]
		var n: Vector2 = (target - last).normalized()
		var to := from + Vector3(n.x, 0, n.y) * 0.25
		aim_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		aim_mesh.surface_set_color(Color(1, 0.9, 0.3, 0.9))
		aim_mesh.surface_add_vertex(from + Vector3(0, 0.003, 0))
		aim_mesh.surface_set_color(Color(1, 0.9, 0.3, 0.2))
		aim_mesh.surface_add_vertex(to + Vector3(0, 0.003, 0))
		aim_mesh.surface_end()

	_update_hud("قوة الضربة: %d%%" % int(_power() * 100.0))


func _take_shot() -> void:
	aim_mesh.clear_surfaces()
	stick.visible = false
	var power := _power()
	if pull_vec.length() < PULL_MIN or power <= 0.0:
		_update_hud("")
		return
	var cue := PoolPhysics.find(balls, 0)
	PoolPhysics.strike(cue, _shot_vector(), power * PoolPhysics.MAX_SPEED, spin.x, spin.y)
	spin = Vector2.ZERO
	spin_pad.queue_redraw()
	pocketed_list.clear()
	first_hit = -1
	cue_pocketed = false
	state = State.MOVING
	_update_hud("")


# ---------------------------------------------------------------- simulation

func _process(delta: float) -> void:
	time_now += delta
	if state == State.MOVING:
		shot_events.clear()
		PoolPhysics.advance(balls, minf(delta, 1.0 / 30.0), shot_events)
		_handle_events()
		_sync_nodes()
		if not PoolPhysics.is_moving(balls):
			_end_shot()
	_roll_balls(delta)


func _handle_events() -> void:
	for e in shot_events:
		match e.type:
			"ball":
				_play("click")
				if first_hit == -1 and (e.a == 0 or e.b == 0):
					first_hit = e.b if e.a == 0 else e.a
			"pocket":
				pocketed_list.append(e.id)
				if e.id == 0:
					cue_pocketed = true
				_play("pocket")
				_sink(e.id)
			"cushion":
				if time_now - last_cushion_t > 0.08:
					last_cushion_t = time_now
					_play("cushion")


func _sink(id: int) -> void:
	var n: Node3D = nodes[id]
	var tw := create_tween()
	sink_tweens[id] = tw
	tw.tween_property(n, "position:y", -0.05, 0.3)
	tw.parallel().tween_property(n, "scale", Vector3.ZERO, 0.3)
	tw.tween_callback(func():
		n.visible = false
		sink_tweens.erase(id))


func _roll_balls(delta: float) -> void:
	for b in balls:
		if not b.alive or b.v.length() <= 0.0:
			continue
		var v3 := Vector3(b.v.x, 0, b.v.y)
		var axis := Vector3(-v3.z, 0, v3.x).normalized()
		var n: Node3D = nodes[b.id]
		n.rotate(axis, b.v.length() * delta / PoolPhysics.R)


func _end_shot() -> void:
	rules.resolve(pocketed_list, first_hit, cue_pocketed, balls)
	pocketed_list.clear()
	first_hit = -1
	cue_pocketed = false
	if rules.winner != -1:
		state = State.OVER
		over_label.text = "فاز " + player_names[rules.winner] + "\n" + rules.over_reason
		over_panel.visible = true
		_update_hud("")
		return
	if rules.ball_in_hand:
		var cue := PoolPhysics.find(balls, 0)
		if not cue.alive:
			cue.alive = true
			cue.p = Vector2(PoolPhysics.W * 0.25, PoolPhysics.H * 0.5)
			cue.v = Vector2.ZERO
		_sync_nodes()
		state = State.PLACING
		ghost.visible = false
		_update_hud(rules.message)
		return
	state = State.AIM
	_sync_nodes()
	_update_hud(rules.message)
