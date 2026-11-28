extends Control

signal ProfileLoaded

@onready var close_button: Button = $Panel/VBox/TopBar/CloseButton
@onready var save_button: Button = $Panel/VBox/TopBar/SaveButton
@onready var status_label: Label = $Panel/StatusLabel
@onready var tab_container: TabContainer = $Panel/VBox/TabContainer

const EDITABLE_PROFILE_KEYS: Array[String] = [
	"Gold",
	"NumShards",
	"Shard",
	"DuelistCharges",
	"Quests",
	"ItemStash",
	"Artifacts",
	"Ingredients"
]

var profile_data: Dictionary
var section_tabs: Array = []
var _overlay_scene: Node
var _overlay_scene_process_mode: Node.ProcessMode
var _global_menus_was_processing: bool

## Tab display names
var tab_names: Array[String] = [
	"General",
	"Quests",
	"Items",
	"Artifacts",
	"Blessings"
]

func _ready():	
	visible = false

	if close_button:
		close_button.pressed.connect(_on_close_pressed)
	if save_button:
		save_button.pressed.connect(_on_save_pressed)
		save_button.disabled = true

	if DisplayServer.get_name() == "headless":
		ProfileLoaded.connect(_end_testrun)
	
	var has_tab_warnings: bool = _setup_tabs()
	if not has_tab_warnings:
		_set_status("Press F1 to toggle the save editor.")

	_load_profile()
	set_process_input(true)
	
func _end_testrun():
	Global.quit_game("Headless run complete")

func _setup_tabs() -> bool:
	var warnings: PackedStringArray = []
	var quests_tab: Node
	var blessings_tab: Node

	for i in tab_names.size():
		var tab_scene_path: String = "res://dlcs/dlc_saveeditor/tab_%s.tscn" % tab_names[i].to_lower()
		var tab_resource: Resource = load(tab_scene_path)
		if not (tab_resource is PackedScene):
			warnings.append("Could not load tab scene " + tab_scene_path)
			continue

		var tab_scene: PackedScene = tab_resource as PackedScene
		var tab_instance: Node = tab_scene.instantiate()
		if tab_instance == null:
			warnings.append("Could not instantiate tab " + tab_scene_path)
			continue
		if not (tab_instance is Control):
			warnings.append("Tab scene root is not a Control: " + tab_scene_path)
			tab_instance.free()
			continue

		tab_instance.name = tab_names[i]
		tab_container.add_child(tab_instance)
		section_tabs.append(tab_instance)
		if tab_names[i] == "Quests":
			quests_tab = tab_instance
		elif tab_names[i] == "Blessings":
			blessings_tab = tab_instance

	if quests_tab == null or blessings_tab == null:
		warnings.append("Could not connect Blessing quest tracking: Quests or Blessings tab is unavailable.")
	elif not blessings_tab.has_signal("track_quest_requested") or not quests_tab.has_method("track_quest_by_id") or not quests_tab.has_signal("tracked_quest_changed") or not blessings_tab.has_method("set_tracked_quest_id"):
		warnings.append("Could not connect Blessing quest tracking: required signal or method is unavailable.")
	else:
		var track_quest_callback: Callable = Callable(quests_tab, "track_quest_by_id")
		if not blessings_tab.is_connected("track_quest_requested", track_quest_callback):
			var connect_result: Error = blessings_tab.connect("track_quest_requested", track_quest_callback)
			if connect_result != OK:
				warnings.append("Could not connect Blessing Track buttons to the Quests tab.")
		var tracked_quest_callback: Callable = Callable(blessings_tab, "set_tracked_quest_id")
		if not quests_tab.is_connected("tracked_quest_changed", tracked_quest_callback):
			var state_connect_result: Error = quests_tab.connect("tracked_quest_changed", tracked_quest_callback)
			if state_connect_result != OK:
				warnings.append("Could not synchronize tracked-quest state with the Blessings tab.")

	var registered_tab_count: int = tab_container.get_tab_count()
	var registered_tab_titles: PackedStringArray = []
	for tab_index in registered_tab_count:
		registered_tab_titles.append(tab_container.get_tab_title(tab_index))
	print("Save editor registered %d tabs: %s" % [registered_tab_count, ", ".join(registered_tab_titles)])
	if registered_tab_count != tab_names.size():
		warnings.append("Expected %d tabs but registered %d." % [tab_names.size(), registered_tab_count])
	if registered_tab_count > 0:
		tab_container.current_tab = 0

	if not warnings.is_empty():
		_set_status("Warning: " + "; ".join(warnings))
	return not warnings.is_empty()

func _input(event):
	if visible and event is InputEventKey and event.keycode == KEY_ESCAPE and event.pressed and not event.echo:
		toggle_visibility()
		get_viewport().set_input_as_handled()

func _unhandled_input(event):
	if event is InputEventKey and event.keycode == KEY_F1 and event.pressed:
		toggle_visibility()

func toggle_visibility():
	visible = !visible
	if visible:
		open_editor()
	else:
		close_editor()

func open_editor():
	# Pause the game
	if GlobalMenus:
		if GameState.CurrentState == GameState.States.Overworld:
			_overlay_scene = GameState.CurrentScene
			if is_instance_valid(_overlay_scene):
				_overlay_scene_process_mode = _overlay_scene.process_mode
				_overlay_scene.process_mode = Node.PROCESS_MODE_PAUSABLE
		_global_menus_was_processing = GlobalMenus.is_processing()
		GlobalMenus.set_process(false)
		GlobalMenus.pauseForOverlay()

func close_editor():
	# Unpause the game
	if GlobalMenus:
		await GlobalMenus.unpauseFromOverlay()
	if is_instance_valid(_overlay_scene):
		_overlay_scene.process_mode = _overlay_scene_process_mode
		_overlay_scene = null
	if GlobalMenus:
		GlobalMenus.set_process(_global_menus_was_processing)

func _on_close_pressed():
	toggle_visibility()

func _load_profile():
	_set_status("Loading profile...")

	profile_data = _create_editable_profile_data(Global.PlayerProfile)
	display_profile(Global.PlayerProfile)
	save_button.disabled = false
	tab_container.visible = true
	_set_status("Profile loaded successfully.")
	ProfileLoaded.emit()

func _on_save_pressed():
	if profile_data == null:
		_set_status("Error: No profile loaded.")
		return

	var quest_completion_before: Dictionary = _snapshot_quest_completion_state()

	# Collect edited data from all tabs
	collect_profile_data()

	_set_status("Saving profile...")

	_merge_profile_data(Global.PlayerProfile, profile_data)
	_reconcile_quest_state(quest_completion_before)
	_refresh_blessings_quest_state()
	Global.savePlayerProfile(false)
	
	_set_status("Profile saved successfully.")

func _refresh_blessings_quest_state() -> void:
	var blessings_tab: Node = tab_container.get_node_or_null("Blessings")
	if blessings_tab != null and blessings_tab.has_method("refresh_completed_quest_state"):
		blessings_tab.call("refresh_completed_quest_state", Global.PlayerProfile.get("Quests", []))

func _snapshot_quest_completion_state() -> Dictionary:
	var completion_state: Dictionary = {}
	var quest_pool: Variant = Global.QuestPool
	if quest_pool == null:
		return completion_state
	var quest_resources: Variant = quest_pool.get("Quests")
	if not quest_resources is Array:
		return completion_state
	for quest_resource in quest_resources:
		if not quest_resource is Object or not is_instance_valid(quest_resource) or not quest_resource.has_method("is_completed"):
			continue
		var quest_id: String = str(quest_resource.get("ID"))
		if not quest_id.is_empty():
			completion_state[quest_id] = bool(quest_resource.call("is_completed"))
	return completion_state

func _reconcile_quest_state(completion_state_before: Dictionary) -> void:
	var quest_pool: Variant = Global.QuestPool
	if quest_pool == null or not quest_pool.has_method("load_quests"):
		return
	var quest_profile_entries: Variant = Global.PlayerProfile.get("Quests", [])
	if not quest_profile_entries is Array:
		return
	for quest_profile_entry in quest_profile_entries:
		if not quest_profile_entry is Dictionary or not quest_profile_entry.has("ID"):
			return

	quest_pool.call("load_quests")
	var quest_resources: Variant = quest_pool.get("Quests")
	if not quest_resources is Array:
		return
	var saved_entries_by_id: Dictionary = {}
	for entry_index in quest_profile_entries.size():
		var quest_profile_entry: Dictionary = quest_profile_entries[entry_index]
		var quest_id: String = str(quest_profile_entry.get("ID", ""))
		if not quest_id.is_empty():
			saved_entries_by_id[quest_id] = {"index": entry_index, "data": quest_profile_entry}

	var newly_completed_quest_ids: Dictionary = {}
	for quest_resource in quest_resources:
		if not quest_resource is Object or not is_instance_valid(quest_resource) or not quest_resource.has_method("set_data"):
			continue
		var quest_id: String = str(quest_resource.get("ID"))
		if quest_id.is_empty() or not saved_entries_by_id.has(quest_id):
			continue

		var saved_entry_info: Dictionary = saved_entries_by_id[quest_id]
		var entry_index: int = int(saved_entry_info["index"])
		var quest_data: Dictionary = saved_entry_info["data"].duplicate(true)
		var was_completed: bool = bool(completion_state_before.get(quest_id, false))
		var previous_count: int = int(quest_resource.get("_count"))
		var previous_hidden: bool = bool(quest_resource.get("IsHidden"))
		var should_be_completed: bool = bool(quest_data.get("completed", false))
		if was_completed and not should_be_completed:
			quest_data["count"] = 0
			quest_resource.set("_count", 0)

		quest_data["ID"] = quest_id
		quest_data["count"] = int(quest_data.get("count", 0))
		quest_data["completed"] = should_be_completed
		quest_data["hidden"] = bool(quest_data.get("hidden", false))
		quest_profile_entries[entry_index] = quest_data
		quest_resource.call("set_data", quest_data)
		if quest_resource.has_method("check_signal_connection"):
			quest_resource.call("check_signal_connection")
		if quest_pool.has_method("set_quest_profile_data"):
			quest_pool.call("set_quest_profile_data", quest_resource)

		var is_completed: bool = bool(quest_resource.call("is_completed"))
		if previous_count != int(quest_resource.get("_count")) or was_completed != is_completed:
			quest_resource.emit_signal("QuestProgressed", quest_resource)
		if previous_hidden != bool(quest_resource.get("IsHidden")):
			quest_resource.emit_signal("QuestHiddenStateChanged", quest_resource)
		if was_completed or not is_completed:
			continue
		newly_completed_quest_ids[quest_id] = true
		_unlock_board_for_completed_quest(quest_pool, quest_id)
		_activate_quest_tag_if_applicable(quest_resource, quest_id)
		if quest_pool.has_signal("QuestCompleted"):
			quest_pool.emit_signal("QuestCompleted", quest_resource)

	_refresh_quest_gating_nodes(quest_pool, newly_completed_quest_ids)

func _unlock_board_for_completed_quest(quest_pool: Variant, quest_id: String) -> void:
	var board_unlocks: Variant = quest_pool.get("QuestBoardUnlocks")
	if not board_unlocks is Dictionary or not board_unlocks.has(quest_id):
		return
	var board_enum_name: String = str(board_unlocks[quest_id])
	var board_enum_values: Dictionary = QuestPoolResource.QuestBoardEnum
	if not board_enum_values.has(board_enum_name):
		return
	var board_index: int = int(board_enum_values[board_enum_name])
	var quest_boards: Variant = quest_pool.get("QuestBoards")
	if not quest_boards is Array or board_index < 0 or board_index >= quest_boards.size():
		return
	var board: Variant = quest_boards[board_index]
	if not board is Dictionary:
		return
	var board_name: String = str(board.get("board_name", ""))
	var unlocked_boards: Variant = Global.PlayerProfile.get("QuestBoards", [])
	if board_name.is_empty() or not unlocked_boards is Array or unlocked_boards.has(board_name):
		return
	if quest_pool.has_method("unlock_quest_board"):
		quest_pool.call("unlock_quest_board", board_index)

func _activate_quest_tag_if_applicable(quest_resource: Variant, quest_id: String) -> void:
	if not bool(quest_resource.get("RewardInSameRun")) or not Global.is_world_ready():
		return
	var active_world: Variant = Global.World
	if active_world == null:
		return
	var tags: Variant = active_world.get("Tags")
	if tags != null and tags.has_method("setTagActive"):
		tags.call("setTagActive", quest_id)

func _refresh_quest_gating_nodes(quest_pool: Variant, newly_completed_quest_ids: Dictionary) -> void:
	if newly_completed_quest_ids.is_empty():
		return
	var scene_tree_root: Window = get_tree().root
	var active_nodes: Array[Node] = [scene_tree_root]
	active_nodes.append_array(scene_tree_root.find_children("*", "", true, false))
	for gating_node in active_nodes:
		if not gating_node.has_method("first_time_unlock") or not gating_node.has_method("set_active"):
			continue
		var gating_script: Variant = gating_node.get_script()
		if not gating_script is Script or gating_script.resource_path.get_file() != "QuestGating.gd":
			continue
		if gating_node.is_queued_for_deletion():
			continue
		var gating_parent: Variant = gating_node.get("parent")
		if gating_parent == null or not is_instance_valid(gating_parent):
			continue

		var unlocked_by_quest_id: String = str(gating_node.get("UnlockedByQuestID"))
		var additional_quest_ids: Variant = gating_node.get("AndAnyAdditionalQuestID")
		var matches_new_completion: bool = newly_completed_quest_ids.has(unlocked_by_quest_id)
		if additional_quest_ids is Array:
			for additional_quest_id in additional_quest_ids:
				if newly_completed_quest_ids.has(str(additional_quest_id)):
					matches_new_completion = true
					break
		if not matches_new_completion or unlocked_by_quest_id.is_empty():
			continue
		if not bool(quest_pool.call("is_quest_complete", unlocked_by_quest_id)):
			continue

		if additional_quest_ids is Array and not additional_quest_ids.is_empty():
			var has_completed_additional_quest: bool = false
			for additional_quest_id in additional_quest_ids:
				if bool(quest_pool.call("is_quest_complete", str(additional_quest_id))):
					has_completed_additional_quest = true
					break
			if not has_completed_additional_quest:
				continue

		var unlock_key: String = str(gating_node.get("UnlockKey"))
		var unlock_key_is_set: bool = not unlock_key.is_empty() and bool(quest_pool.call("is_unlock_key_set", unlock_key))
		if unlock_key_is_set:
			gating_node.call("set_active", bool(gating_node.get("IsActiveWhenQuestUnlocked")))
		else:
			gating_node.call("first_time_unlock")
			if not unlock_key.is_empty() and quest_pool.has_method("set_unlock_key"):
				quest_pool.call("set_unlock_key", unlock_key)

func display_profile(data):
	if data == null:
		return

	if data is Dictionary:
		for tab in section_tabs:
			tab.load_from_profile(data)
	else:
		_set_status("Profile data is not a Dictionary.")

func collect_profile_data():
	if profile_data == null:
		return

	for tab in section_tabs:
		tab.apply_to_profile(profile_data)

func _get_editable_profile_keys() -> Array[String]:
	var field_keys: Array[String] = []
	for field_key in EDITABLE_PROFILE_KEYS:
		field_keys.append(str(field_key))
	for tab in section_tabs:
		if not tab.has_method("get_potion_profile_keys"):
			continue
		for potion_key in tab.call("get_potion_profile_keys"):
			var field_key: String = str(potion_key)
			if not field_key.is_empty() and not field_keys.has(field_key):
				field_keys.append(field_key)
	return field_keys

func _create_editable_profile_data(source_profile: Dictionary) -> Dictionary:
	var editable_data: Dictionary = {}
	for field_key in _get_editable_profile_keys():
		if source_profile.has(field_key):
			editable_data[field_key] = _duplicate_profile_value(source_profile[field_key])
	return editable_data

func _merge_profile_data(target_profile: Dictionary, edited_profile_data: Dictionary) -> void:
	for field_key in edited_profile_data:
		target_profile[field_key] = _duplicate_profile_value(edited_profile_data[field_key])

func _duplicate_profile_value(value: Variant) -> Variant:
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	if typeof(value) in [TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY]:
		return value.duplicate()
	return value

func _set_status(text: String):
	if status_label:
		status_label.text = text
	print("[SaveEditor] " + text)
