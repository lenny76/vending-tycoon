extends SceneTree

# ---------------------------------------------------------------------------
# gen_suoni.gd — Genera gli effetti sonori 8-bit di Vending Tycoon (v0.5.0).
# Esecuzione (dalla radice del progetto):
#   godot --headless --path . --script tools/gen_suoni.gd
# Scrive WAV PCM 16-bit mono in assets/suoni/. Sintesi deterministica:
# stessi file a ogni esecuzione (il rumore usa un RNG con seme fisso).
# Stile chiptune: onde quadra/saw semplici, envelope rapidi, nessun riverbero.
# ---------------------------------------------------------------------------

const SR := 44100             # frequenza di campionamento (Hz)
const NOISE_SEED := 20261222  # seme fisso: generazione riproducibile


func _init() -> void:
	print("=== Generazione effetti sonori 8-bit ===")
	var da := DirAccess.open("res://assets")
	if da == null:
		print("ERRORE: res://assets non accessibile")
		quit(1)
		return
	if not da.dir_exists("suoni"):
		var err := da.make_dir("suoni")
		if err != OK:
			print("ERRORE: impossibile creare assets/suoni (%s)" % error_string(err))
			quit(1)
			return
	var jobs := [
		{"name": "moneta", "desc": "incasso/vendita", "samples": _moneta()},
		{"name": "erogazione", "desc": "rifornimento", "samples": _erogazione()},
		{"name": "guasto", "desc": "macchina rotta", "samples": _guasto()},
	]
	var failed := false
	for j in jobs:
		var name := String(j["name"])
		var desc := String(j["desc"])
		var samples: PackedFloat32Array = j["samples"]
		var path := "res://assets/suoni/%s.wav" % name
		var err := _write_wav(path, samples)
		if err != OK:
			print("ERRORE: scrittura %s fallita (%s)" % [path, error_string(err)])
			failed = true
		else:
			print("OK %s (%s): %.2f s, picco %.2f" \
					% [path, desc, float(samples.size()) / SR, _peak(samples)])
	if failed:
		print("=== Fine: generazione fallita ===")
		quit(1)
	else:
		print("=== Fine: tutti i file scritti ===")
		quit(0)


# --- Moneta: due note quadrate alte (Si5 -> Mi6), come un gettone ----------
# Attacco rapido, la seconda nota decade fino alla fine: suono brillante e
# positivo, breve (~0.29 s).
func _moneta() -> PackedFloat32Array:
	var n_a := int(0.07 * SR)           # prima nota (Si5)
	var n_b := int(0.22 * SR)           # seconda nota (Mi6) con coda
	var total := n_a + n_b
	var out := PackedFloat32Array()
	out.resize(total)
	var phase := 0.0
	for i in total:
		var t := float(i) / SR
		var f := 987.77 if i < n_a else 1318.51   # Si5 -> Mi6
		phase += f / SR
		var env := 1.0
		if i < n_a:
			# attack 3 ms, leggera caduta verso il confine delle note
			env = minf(t / 0.003, 1.0) * (1.0 - 0.25 * (t / 0.07))
		else:
			var t2 := t - 0.07
			env = minf(t2 / 0.003, 1.0) * exp(-t2 * 8.0)
		out[i] = _square(phase) * env * 0.8
	return out


# --- Erogazione: tonfo basso + rumore breve --------------------------------
# Il prodotto che cade nella vaschetta: tonfo quadra 190->95 Hz, poi un
# rumore a cadenza rapida con un tick secco iniziale (~0.23 s).
func _erogazione() -> PackedFloat32Array:
	var n_thud := int(0.06 * SR)
	var n_tail := int(0.17 * SR)
	var total := n_thud + n_tail
	var out := PackedFloat32Array()
	out.resize(total)
	var rng := RandomNumberGenerator.new()
	rng.seed = NOISE_SEED
	var phase := 0.0
	for i in total:
		var t := float(i) / SR
		var s := 0.0
		if i < n_thud:
			# Tonfo: attack 2 ms, decay rapido.
			var tt := t / 0.06
			var f := lerpf(190.0, 95.0, tt)
			phase += f / SR
			var env := minf(t / 0.002, 1.0) * exp(-t * 30.0)
			s += _square(phase) * env * 0.9
		else:
			# Rumore: decade in fretta, come il prodotto in vaschetta.
			var t2 := (t - 0.06) / 0.17
			var env2 := exp(-t2 * 14.0)
			s += (rng.randf() * 2.0 - 1.0) * env2 * 0.5
			if i == n_thud:
				s += 0.5   # tick secco d'attacco
		out[i] = s
	return out


# --- Guasto: discesa allarmata con tremolo ----------------------------------
# Bend esponenziale 440->140 Hz con tremolo a ~11 Hz: negativo e urgente,
# senza essere fastidioso (~0.42 s).
func _guasto() -> PackedFloat32Array:
	var dur := 0.42
	var total := int(dur * SR)
	var out := PackedFloat32Array()
	out.resize(total)
	var phase := 0.0
	for i in total:
		var t := float(i) / SR
		var k := t / dur
		var f := 440.0 * pow(140.0 / 440.0, k)   # bend discendente
		phase += f / SR
		var trem := 0.65 + 0.35 * sin(TAU * 11.0 * t)
		var env := minf(t / 0.005, 1.0) * (1.0 - 0.7 * k)
		out[i] = _square(phase) * trem * env * 0.75
	return out


# --- Sintesi e I/O ----------------------------------------------------------

# Onda quadra unitaria con fase continua (in supporto ai bend di frequenza).
func _square(phase: float) -> float:
	return 1.0 if fmod(phase, 1.0) < 0.5 else -1.0


func _peak(samples: PackedFloat32Array) -> float:
	var m := 0.0
	for s in samples:
		m = maxf(m, absf(s))
	return m


# Scrittura WAV RIFF: PCM 16-bit, mono, little-endian (formato che Godot
# importa senza conversioni e che le web build gestiscono nativamente).
func _write_wav(path: String, samples: PackedFloat32Array) -> Error:
	var data_len := samples.size() * 2
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	_store_tag(f, "RIFF")
	_store_u32(f, 36 + data_len)
	_store_tag(f, "WAVE")
	_store_tag(f, "fmt ")
	_store_u32(f, 16)        # dimensione del chunk fmt (PCM)
	f.store_16(1)            # format: PCM intero
	f.store_16(1)            # canali: mono
	f.store_32(SR)           # frequenza di campionamento
	f.store_32(SR * 2)       # byte rate
	f.store_16(2)            # block align
	f.store_16(16)           # bit per campione
	_store_tag(f, "data")
	_store_u32(f, data_len)
	for s in samples:
		f.store_16(clampi(int(round(s * 32767.0)), -32768, 32767))
	f.flush()
	var err: Error = f.get_error()
	f.close()
	return err


func _store_tag(f: FileAccess, tag: String) -> void:
	f.store_buffer(tag.to_ascii_buffer())


func _store_u32(f: FileAccess, v: int) -> void:
	f.store_32(v)