class_name ThemePalette
extends RefCounted

const BG_ROOT := Color("#0F141B")
const BG_HEADER := Color("#131A24")
const BG_CARD := Color("#171F2A")
const BG_ELEVATED := Color("#1E2937")
const BORDER_SUBTLE := Color("#2D3B4E")

const TEXT_PRIMARY := Color("#E5ECF4")
const TEXT_SECONDARY := Color("#94A3B8")
const TEXT_MUTED := Color("#64748B")

const ACCENT := Color("#38BDF8")
const ACCENT_BG := Color(0.22, 0.74, 0.97, 0.16)
const SUCCESS := Color("#22C55E")
const SUCCESS_BG := Color(0.13, 0.77, 0.37, 0.18)
const WARNING := Color("#F59E0B")
const WARNING_BG := Color(0.96, 0.62, 0.04, 0.18)
const DANGER := Color("#EF4444")
const DANGER_BG := Color(0.94, 0.27, 0.27, 0.18)
const NEUTRAL_BG := Color(0.28, 0.34, 0.42, 0.22)


static func make_pill_style(bg: Color, border: Color, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


static func make_card_style(bg: Color = BG_CARD, border: Color = BORDER_SUBTLE, radius: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	return sb
