class_name UIStyle
extends RefCounted
## Shared look for all UI: dark weathered panels, warm off-white text, rust-orange accent.

const TEXT := Color(0.9, 0.87, 0.8)
const TEXT_DIM := Color(0.62, 0.6, 0.55)
const ACCENT := Color(0.82, 0.44, 0.18)
const PANEL := Color(0.075, 0.075, 0.07, 0.86)
const PANEL_LIGHT := Color(0.14, 0.135, 0.125, 0.9)
const SLOT := Color(0.2, 0.195, 0.18, 0.62)
const SLOT_HOVER := Color(0.3, 0.29, 0.26, 0.8)
const HEALTH := Color(0.74, 0.24, 0.2)
const FOOD := Color(0.86, 0.58, 0.2)
const WATER := Color(0.27, 0.58, 0.84)
# inventory screen: muted grey, slightly see-through, square edges
const INV_PANEL := Color(0.17, 0.17, 0.165, 0.78)
const INV_PANEL_DARK := Color(0.1, 0.1, 0.098, 0.72)
const INV_BORDER := Color(1, 1, 1, 0.09)
const INV_SLOT := Color(0.06, 0.06, 0.058, 0.5)
const INV_SLOT_HOVER := Color(0.25, 0.25, 0.24, 0.6)
const SELECT := Color(0.86, 0.82, 0.72)
const OK := Color(0.55, 0.68, 0.42)
const BAD := Color(0.78, 0.36, 0.3)

static var _title_font: FontVariation
static var _body_font: FontVariation


static func title_font() -> Font:
	if _title_font == null:
		_title_font = FontVariation.new()
		_title_font.base_font = load("res://assets/fonts/Oswald.ttf")
		_title_font.variation_opentype = {"wght": 600}
	return _title_font


static func body_font() -> Font:
	if _body_font == null:
		_body_font = FontVariation.new()
		_body_font.base_font = load("res://assets/fonts/RobotoCondensed.ttf")
		_body_font.variation_opentype = {"wght": 500}
	return _body_font


static func box(bg: Color, radius := 4, border := Color(1, 1, 1, 0.05), border_w := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(border_w)
	s.anti_aliasing = true
	return s


static func label(text: String, size := 16, color := TEXT, title := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", title_font() if title else body_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


static func format_qty(q: int) -> String:
	if q >= 1000:
		return "%.1fk" % (q / 1000.0)
	return "x%d" % q
