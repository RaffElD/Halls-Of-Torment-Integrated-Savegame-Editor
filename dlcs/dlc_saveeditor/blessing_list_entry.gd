extends TextureRect

signal track_quest_requested(quest_id: String)

const EMPTY_ICON: Texture2D = preload("res://Sprites/Icons/Blessings/bless_EMPTY.tres")
const RANK_OFF_TEXTURE: Texture2D = preload("res://Sprites/UI_gfx/blessing_rank_off.png")
const RANK_ON_TEXTURE: Texture2D = preload("res://Sprites/UI_gfx/blessing_rank.png")
const LOCKED_BACKGROUND_TINT := Color(0.72, 0.67, 0.57, 1.0)
const LOCKED_ICON_TINT := Color(0.62, 0.62, 0.62, 1.0)
const LOCKED_FRAME_TINT := Color(0.85, 0.63, 0.34, 1.0)
const LOCKED_INFO_TINT := Color(1.0, 0.78, 0.48, 1.0)

@onready var icon_rect: TextureRect = %Icon
@onready var name_label: Label = %Name
@onready var description_label: RichTextLabel = %Description
@onready var rank_counter: HBoxContainer = %RankCounter
@onready var total_bonus_label: Label = %TotalBonusLabel
@onready var unlock_row: BoxContainer = %UnlockRow
@onready var unlock_info_label: Label = %UnlockInfo
@onready var track_quest_button: Button = %TrackQuestButton
@onready var frame: NinePatchRect = $Frame

var _required_quest_id: String = ""
var _tracked_marker: Panel

func _ready() -> void:
	track_quest_button.pressed.connect(_on_track_quest_pressed)
	_tracked_marker = Panel.new()
	_tracked_marker.name = "TrackedMarker"
	_tracked_marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tracked_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tracked_marker.visible = false
	var tracked_border := StyleBoxFlat.new()
	tracked_border.bg_color = Color.TRANSPARENT
	tracked_border.set_border_width_all(2)
	tracked_border.border_color = Color(1.0, 0.0, 0.0, 1.0)
	_tracked_marker.add_theme_stylebox_override("panel", tracked_border)
	track_quest_button.add_child(_tracked_marker)

func configure(display_name: String, description: String, icon_texture: Texture2D, current_level: int, max_levels: int, bonus_text: String, is_unlocked: bool, unlock_info: String, saved_state_text: String, show_rank: bool, required_quest_id: String = "") -> void:
	name_label.text = display_name
	description_label.text = description
	icon_rect.texture = icon_texture if icon_texture != null else EMPTY_ICON
	total_bonus_label.text = bonus_text
	var is_locked: bool = not is_unlocked
	self_modulate = LOCKED_BACKGROUND_TINT if is_locked else Color.WHITE
	icon_rect.modulate = LOCKED_ICON_TINT if is_locked else Color.WHITE
	frame.modulate = LOCKED_FRAME_TINT if is_locked else Color.WHITE
	unlock_info_label.self_modulate = LOCKED_INFO_TINT if is_locked else Color.WHITE
	_required_quest_id = required_quest_id
	track_quest_button.visible = is_locked and not _required_quest_id.is_empty()
	track_quest_button.tooltip_text = "Track the quest that unlocks this Blessing" if track_quest_button.visible else ""
	var show_rank_counter: bool = is_unlocked and show_rank
	rank_counter.visible = show_rank_counter
	if show_rank_counter:
		unlock_info_label.text = ""
	else:
		unlock_info_label.text = unlock_info if not is_unlocked else saved_state_text
	unlock_row.visible = not show_rank_counter
	var rank_index: int = 0
	var visible_level: int = clampi(current_level, 0, maxi(max_levels, 0))
	for child in rank_counter.get_children():
		if not child is NinePatchRect:
			continue
		child.visible = rank_index < max_levels
		child.texture = RANK_ON_TEXTURE if rank_index < visible_level else RANK_OFF_TEXTURE
		rank_index += 1

func set_tracked(is_tracked: bool) -> void:
	if is_instance_valid(_tracked_marker):
		_tracked_marker.visible = is_tracked and track_quest_button.visible

func _on_track_quest_pressed() -> void:
	if not _required_quest_id.is_empty():
		track_quest_requested.emit(_required_quest_id)
		print("[BlessingsEntry] Track button pressed on: %s" % name_label.text)
		