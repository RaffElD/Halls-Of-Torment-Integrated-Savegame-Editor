extends "res://dlcs/dlc_saveeditor/section_tab.gd"

const SHARD_CURRENCY_MIGRATION_VERSION: int = 45

@onready var profile_version_label: Label = $VBox/ProfileVersionRow/Value
@onready var leaderboard_version_label: Label = $VBox/LeaderBoardVersionRow/Value
@onready var gold_spin: SpinBox = $VBox/GoldRow/SpinBox
@onready var shards_row: HBoxContainer = $VBox/ShardsRow
@onready var shards_spin: SpinBox = $VBox/ShardsRow/SpinBox
@onready var shard_row: HBoxContainer = $VBox/ShardRow
@onready var shard_spin: SpinBox = $VBox/ShardRow/SpinBox
@onready var other_fields_container: VBoxContainer = $VBox/OtherFieldsSection/OtherFieldsScroll/OtherFieldsContainer
@onready var status_label: Label = $VBox/StatusLabel

var _typed_field_editor_script: Script
var _other_fields_editor: Control
var _profile_version: int = 0

func _ready() -> void:
	_typed_field_editor_script = load("res://dlcs/dlc_saveeditor/typed_field_editor.gd") as Script
	_other_fields_editor = _typed_field_editor_script.new() as Control
	_other_fields_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	other_fields_container.add_child(_other_fields_editor)

func load_from_profile(data: Dictionary) -> void:
	if data == null:
		status_label.text = "No profile data loaded."
		return

	status_label.text = ""
	var profile_version: int = int(get_profile_value(data, "ProfileVersion", 0))
	_profile_version = profile_version
	profile_version_label.text = str(profile_version)
	leaderboard_version_label.text = str(get_profile_value(data, "LeaderBoardVersion", 0))
	var uses_num_shards: bool = profile_version >= SHARD_CURRENCY_MIGRATION_VERSION
	shards_row.visible = uses_num_shards
	shard_row.visible = not uses_num_shards
	gold_spin.value = float(int(get_profile_value(data, "Gold", 0)))
	shards_spin.value = float(int(get_profile_value(data, "NumShards", 0)))
	shard_spin.value = float(int(get_profile_value(data, "Shard", 0)))
	_other_fields_editor.call("set_value", int(get_profile_value(data, "DuelistCharges", 0)), "Duelist Charges")

func apply_to_profile(data: Dictionary) -> void:
	if data == null:
		return

	set_profile_value(data, "Gold", int(gold_spin.value))
	if _profile_version >= SHARD_CURRENCY_MIGRATION_VERSION:
		set_profile_value(data, "NumShards", int(shards_spin.value))
	else:
		set_profile_value(data, "Shard", int(shard_spin.value))
	set_profile_value(data, "DuelistCharges", _other_fields_editor.call("get_value"))
