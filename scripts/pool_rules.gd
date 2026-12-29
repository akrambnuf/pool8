class_name PoolRules
extends RefCounted
## 8-ball rules for two local players. Pure logic, no nodes.

var groups := [null, null]     # "solid" or "stripe" per player, null while open
var current := 0
var winner := -1
var ball_in_hand := false
var shots := [0, 0]
var fouls := [0, 0]
var message := ""
var over_reason := ""


static func group_of(id: int) -> String:
	if id == 0 or id == 8:
		return ""
	return "solid" if id <= 7 else "stripe"


static func _left(group: String, balls: Array) -> int:
	var n := 0
	for b in balls:
		if b.alive and group_of(b.id) == group:
			n += 1
	return n


func reset() -> void:
	groups = [null, null]
	current = 0
	winner = -1
	ball_in_hand = false
	shots = [0, 0]
	fouls = [0, 0]
	message = ""
	over_reason = ""


func other(p: int) -> int:
	return 1 - p


func left_for(p: int, balls: Array) -> int:
	if groups[p] == null:
		return 7
	return _left(groups[p], balls)


## Called once the table is still again after a shot.
## pocketed: ids pocketed during the shot, in order. first_hit: first object ball the cue touched, or -1.
## cue_pocketed: true if the cue ball went in. balls: state after the shot.
func resolve(pocketed: Array, first_hit: int, cue_pocketed: bool, balls: Array) -> void:
	var me := current
	var op := other(me)
	shots[me] += 1
	var my_group = groups[me]
	var eight_in := pocketed.has(8)

	var foul := false
	var reason := ""
	if first_hit == -1:
		foul = true
		reason = "لم تُصب أي كرة"
	elif my_group == null:
		if first_hit == 8:
			foul = true
			reason = "أصبت الكرة 8 قبل تحديد المجموعة"
	else:
		var cleared := _left(my_group, balls) == 0
		if cleared:
			if first_hit != 8:
				foul = true
				reason = "يجب إصابة الكرة 8 بعد إدخال مجموعتك"
		elif first_hit == 8 or group_of(first_hit) != my_group:
			foul = true
			reason = "أصبت كرة من غير مجموعتك أولاً"

	if eight_in:
		var cleared_now: bool = my_group != null and _left(my_group, balls) == 0
		if cue_pocketed:
			_finish(op, "أدخلت الكرة البيضاء مع الكرة 8")
		elif foul:
			_finish(op, "أدخلت الكرة 8 بعد خطأ")
		elif not cleared_now:
			_finish(op, "أدخلت الكرة 8 قبل إدخال مجموعتك")
		else:
			_finish(me, "أدخلت الكرة 8 في الوقت الصحيح")
		return

	if cue_pocketed:
		foul = true
		if reason == "":
			reason = "أدخلت الكرة البيضاء"

	if foul:
		fouls[me] += 1
		message = "خطأ: " + reason
		current = op
		ball_in_hand = true
		return

	var assigned_now := false
	if my_group == null:
		assigned_now = _assign_if_needed(me, pocketed)
		my_group = groups[me]

	var own_pocketed := false
	if my_group != null:
		for id in pocketed:
			if group_of(id) == my_group:
				own_pocketed = true
				break

	ball_in_hand = false
	if own_pocketed:
		message = "أدخلت كرة من مجموعتك، تُكمل دورك"
	else:
		current = op
		message = "انتهى دورك"
		if assigned_now:
			message = "تم تحديد المجموعات"
	if pocketed.is_empty():
		message = "لم تدخل أي كرة"


## Assigns groups from the first legal ball pocketed in this shot. Returns true if assigned.
func _assign_if_needed(p: int, pocketed: Array) -> bool:
	if groups[p] != null:
		return false
	for id in pocketed:
		var g := group_of(id)
		if g != "":
			groups[p] = g
			groups[other(p)] = "stripe" if g == "solid" else "solid"
			return true
	return false


func _finish(winner_index: int, reason: String) -> void:
	winner = winner_index
	over_reason = reason
	message = "فاز " + str(winner_index + 1)
	ball_in_hand = false
