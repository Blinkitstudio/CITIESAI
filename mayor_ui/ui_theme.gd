extends RefCounted
## Paleta y Theme del panel del intendente, armados por código (sin recursos
## .tres) para no depender de archivos gráficos.

const BG = Color("0f141b")
const PANEL = Color("161d26")
const CARD = Color("1d2631")
const CARD_HOVER = Color("243040")
const BORDER = Color("2b3746")
const TEXT = Color("e6edf3")
const MUTED = Color("8b98a8")
const ACCENT = Color("4fb3ff")
const GOOD = Color("3fbf7f")
const WARN = Color("f0b429")
const BAD = Color("ef5b5b")

static func box(color: Color, radius: int = 6, border: Color = Color(0, 0, 0, 0), bw: int = 0, pad: int = 8) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = maxi(pad - 3, 2)
	s.content_margin_bottom = maxi(pad - 3, 2)
	return s

static func build() -> Theme:
	var t = Theme.new()
	t.default_font_size = 14
	# Contenedores.
	t.set_stylebox("panel", "PanelContainer", box(PANEL, 10, BORDER, 1, 10))
	t.set_type_variation("Card", "PanelContainer")
	t.set_stylebox("panel", "Card", box(CARD, 8, Color(0, 0, 0, 0), 0, 10))
	t.set_type_variation("CardSelected", "PanelContainer")
	t.set_stylebox("panel", "CardSelected", box(CARD_HOVER, 8, ACCENT, 1, 10))
	t.set_type_variation("TopBar", "PanelContainer")
	t.set_stylebox("panel", "TopBar", box(PANEL, 0, BORDER, 0, 12))
	t.set_type_variation("Toast", "PanelContainer")
	t.set_stylebox("panel", "Toast", box(Color("222c38"), 8, BORDER, 1, 12))
	# Textos.
	t.set_color("font_color", "Label", TEXT)
	t.set_type_variation("Muted", "Label")
	t.set_color("font_color", "Muted", MUTED)
	t.set_font_size("font_size", "Muted", 12)
	t.set_type_variation("Title", "Label")
	t.set_font_size("font_size", "Title", 17)
	t.set_type_variation("Big", "Label")
	t.set_font_size("font_size", "Big", 22)
	t.set_type_variation("Section", "Label")
	t.set_color("font_color", "Section", ACCENT)
	t.set_font_size("font_size", "Section", 13)
	# Botones (OptionButton, MenuButton y CheckBox heredan de Button).
	t.set_stylebox("normal", "Button", box(CARD, 6, BORDER, 1, 10))
	t.set_stylebox("hover", "Button", box(CARD_HOVER, 6, ACCENT.darkened(0.3), 1, 10))
	t.set_stylebox("pressed", "Button", box(ACCENT.darkened(0.45), 6, ACCENT, 1, 10))
	t.set_stylebox("disabled", "Button", box(PANEL, 6, BORDER, 1, 10))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 6, ACCENT.darkened(0.2), 1, 10))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", MUTED.darkened(0.3))
	t.set_type_variation("Primary", "Button")
	t.set_stylebox("normal", "Primary", box(ACCENT.darkened(0.35), 6, ACCENT.darkened(0.1), 1, 10))
	t.set_stylebox("hover", "Primary", box(ACCENT.darkened(0.2), 6, ACCENT, 1, 10))
	t.set_type_variation("Danger", "Button")
	t.set_stylebox("normal", "Danger", box(BAD.darkened(0.6), 6, BAD.darkened(0.2), 1, 10))
	t.set_stylebox("hover", "Danger", box(BAD.darkened(0.45), 6, BAD, 1, 10))
	t.set_type_variation("Flat", "Button")
	t.set_stylebox("normal", "Flat", box(Color(0, 0, 0, 0), 6, Color(0, 0, 0, 0), 0, 8))
	t.set_stylebox("hover", "Flat", box(CARD_HOVER, 6, Color(0, 0, 0, 0), 0, 8))
	t.set_stylebox("pressed", "Flat", box(ACCENT.darkened(0.5), 6, Color(0, 0, 0, 0), 0, 8))
	# Pestañas.
	t.set_stylebox("panel", "TabContainer", box(PANEL, 8, BORDER, 0, 4))
	t.set_stylebox("tab_selected", "TabContainer", box(CARD_HOVER, 6, ACCENT, 0, 7))
	t.set_stylebox("tab_unselected", "TabContainer", box(Color(0, 0, 0, 0), 6, Color(0, 0, 0, 0), 0, 7))
	t.set_stylebox("tab_hovered", "TabContainer", box(CARD, 6, Color(0, 0, 0, 0), 0, 7))
	t.set_color("font_selected_color", "TabContainer", Color.WHITE)
	t.set_color("font_unselected_color", "TabContainer", MUTED)
	t.set_color("font_hovered_color", "TabContainer", TEXT)
	t.set_font_size("font_size", "TabContainer", 12)
	# Entradas.
	t.set_stylebox("normal", "LineEdit", box(BG, 6, BORDER, 1, 8))
	t.set_stylebox("focus", "LineEdit", box(BG, 6, ACCENT, 1, 8))
	t.set_color("font_color", "LineEdit", TEXT)
	# Barras y deslizadores.
	t.set_stylebox("background", "ProgressBar", box(BG, 4, Color(0, 0, 0, 0), 0, 0))
	t.set_stylebox("fill", "ProgressBar", box(ACCENT, 4, Color(0, 0, 0, 0), 0, 0))
	t.set_stylebox("slider", "HSlider", box(BG, 3, BORDER, 1, 0))
	t.set_stylebox("grabber_area", "HSlider", box(ACCENT.darkened(0.2), 3, Color(0, 0, 0, 0), 0, 0))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT, 3, Color(0, 0, 0, 0), 0, 0))
	# Menús y ventanas.
	t.set_stylebox("panel", "PopupMenu", box(PANEL, 6, BORDER, 1, 6))
	t.set_stylebox("hover", "PopupMenu", box(CARD_HOVER, 4, Color(0, 0, 0, 0), 0, 6))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_stylebox("panel", "TooltipPanel", box(Color("222c38"), 6, BORDER, 1, 8))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("embedded_border", "Window", box(PANEL, 8, BORDER, 1, 12))
	t.set_stylebox("panel", "AcceptDialog", box(PANEL, 0, Color(0, 0, 0, 0), 0, 12))
	return t

## Color para un valor 0-1 donde 1 es bueno.
static func grade(x: float) -> Color:
	x = clampf(x, 0.0, 1.0)
	if x < 0.5:
		return BAD.lerp(WARN, x * 2.0)
	return WARN.lerp(GOOD, (x - 0.5) * 2.0)
