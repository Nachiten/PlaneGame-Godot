class_name GameUIAudio
extends RefCounted

## Helpers compartidos de UI (Label/StyleBoxFlat) y síntesis AudioStreamWAV (16-bit mono).


static func make_label(
	text: String,
	font_size: int,
	color: Color,
	align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT,
	outline_size: int = 3,
	outline_alpha: float = 0.95
) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = align
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	if outline_size > 0:
		lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, outline_alpha))
		lbl.add_theme_constant_override("outline_size", outline_size)
	return lbl


static func make_panel_style(
	bg: Color,
	border: Color,
	border_w: int = 1,
	radius: int = 8,
	margin_x: float = 16.0,
	margin_y: float = 8.0
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_w)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin_x
	style.content_margin_right = margin_x
	style.content_margin_top = margin_y
	style.content_margin_bottom = margin_y
	return style


static func build_wav(num_samples: int, sample_fn: Callable, loop: bool = false, sample_rate: int = 44100) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(num_samples * 2)
	for i in range(num_samples):
		var t: float = float(i) / float(sample_rate)
		var sample: float = sample_fn.call(t)
		data.encode_s16(i * 2, clampi(int(sample * 32767.0), -32768, 32767))

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = num_samples
	wav.data = data
	return wav
