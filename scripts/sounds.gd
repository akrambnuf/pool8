class_name PoolSounds
extends RefCounted
## Original sound effects, generated in code (no imported audio files).


static func make(freq: float, dur: float, decay: float, noise: float, pitch_drop: float = 0.0) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(rate)
		var env := exp(-t * decay)
		var f := freq * (1.0 - pitch_drop * t / dur)
		var tone := sin(TAU * f * t)
		var hiss := randf() * 2.0 - 1.0
		var s := (tone * (1.0 - noise) + hiss * noise) * env
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


## ball on ball: short bright click
static func click() -> AudioStreamWAV:
	return make(2600.0, 0.09, 55.0, 0.35)


## ball in pocket: low thump with a little drop
static func pocket() -> AudioStreamWAV:
	return make(180.0, 0.35, 9.0, 0.15, 0.5)


## cushion: soft thud
static func cushion() -> AudioStreamWAV:
	return make(120.0, 0.18, 22.0, 0.45, 0.3)


## menu button tick
static func tick() -> AudioStreamWAV:
	return make(1400.0, 0.05, 90.0, 0.0)
