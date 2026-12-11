extends "res://dlcs/dlc_saveeditor/section_tab.gd"

signal tracked_quest_changed(quest_id: String)

const QUEST_CELL_SIZE := Vector2(56.0, 56.0)
const FALLBACK_QUEST_ICON_PATH := "res://Sprites/Icons/Quests/questicon_029.tres"
const INCOMPLETE_ICON_MODULATE := Color(0.42, 0.42, 0.42, 1.0)
const QUEST_SEARCH_HIGHLIGHT_COLOR := Color(0.0, 0.9, 1.0, 1.0)
const QUEST_DESCRIPTION_ABBREVIATIONS := ["max.", "min.", "e.g.", "i.e.", "etc."]

@onready var board_selector: OptionButton = $VBox/BoardControls/BoardSelector
@onready var tracked_quest_name: Label = $VBox/BoardControls/TrackedQuestName
@onready var reward_search: LineEdit = $VBox/BoardControls/RewardSearch
@onready var quest_grid: GridContainer = $VBox/BoardScroll/BoardCenter/QuestGrid
@onready var quest_tooltip_popup: Control = $QuestTooltipPivot/QuestTooltip
@onready var quest_tooltip_layout: VBoxContainer = $QuestTooltipPivot/QuestTooltip/ContentLayout
@onready var quest_tooltip_content: VBoxContainer = $QuestTooltipPivot/QuestTooltip/ContentLayout/ContentSections
@onready var quest_tooltip_title: Label = $QuestTooltipPivot/QuestTooltip/ContentLayout/ContentTitle
@onready var quest_tooltip_frame: NinePatchRect = $QuestTooltipPivot/QuestTooltip/NinePatchRect

var _quest_resources: Array = []
var _board_metadata: Array = []
var _saved_quests: Array = []
var _saved_quests_value: Variant = []
var _quests_value_is_array: bool = true
var _quest_cards: Array[Dictionary] = []
var _selected_board_index: int = -1
var _profile_loaded: bool = false
var _metadata_override: bool = false
var _metadata_ready: bool = false
var _tracked_quest_id: String = ""
var _reward_search_query: String = ""
var _fallback_quest_icon: Texture2D
var _board_search_icon: Texture2D
var _hovered_quest_button: Control

func _ready() -> void:
	quest_tooltip_popup.visible = false
	_board_search_icon = _create_board_search_icon()
	board_selector.item_selected.connect(_on_board_selected)
	reward_search.text_changed.connect(_on_reward_search_text_changed)
	set_process_input(true)
	await _await_global_resources()
	_connect_quest_pool_signals()
	if not _metadata_override:
		_load_game_quest_metadata()
	_metadata_ready = true
	if _profile_loaded:
		_finish_profile_load()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and event.keycode == KEY_F:
		reward_search.grab_focus()
		get_viewport().set_input_as_handled()

func _on_reward_search_text_changed(query: String) -> void:
	_reward_search_query = query
	_update_reward_search_matches()

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		_hide_quest_tooltip()
		return
	if _hovered_quest_button == null or not is_instance_valid(_hovered_quest_button):
		_hide_quest_tooltip()
		return
	var mouse_position: Vector2 = get_global_mouse_position()
	if not _hovered_quest_button.get_global_rect().has_point(mouse_position):
		_hide_quest_tooltip()
		return
	_position_quest_tooltip(mouse_position)

func _await_global_resources() -> void:
	if _metadata_override or get_node_or_null("/root/Global") == null:
		return
	for _attempt in range(60):
		if _get_game_quest_pool() != null:
			return
		await get_tree().process_frame

func set_quest_metadata_source(quest_resources: Array, quest_boards: Array) -> void:
	_metadata_override = true
	_quest_resources = quest_resources.duplicate()
	_board_metadata = quest_boards.duplicate(true)
	_metadata_ready = true
	if _profile_loaded and is_node_ready():
		_finish_profile_load()

func _get_game_quest_pool() -> Variant:
	var global_node: Node = get_node_or_null("/root/Global")
	if global_node == null:
		return null
	return global_node.get("QuestPool")

func _load_game_quest_metadata() -> void:
	var quest_pool: Variant = _get_game_quest_pool()
	if quest_pool == null:
		return
	var resources: Variant = quest_pool.get("Quests")
	var boards: Variant = quest_pool.get("QuestBoards")
	if resources is Array:
		_quest_resources = resources
	if boards is Array:
		_board_metadata = boards

func load_from_profile(data: Dictionary) -> void:
	if data == null:
		return
	_profile_loaded = true
	_saved_quests_value = _copy_variant(get_profile_value(data, "Quests", []))
	_quests_value_is_array = _saved_quests_value is Array
	_saved_quests = _saved_quests_value.duplicate(true) if _quests_value_is_array else []
	var tracked_quest_value: Variant = get_profile_value(data, "TrackedQuest", "")
	_tracked_quest_id = str(tracked_quest_value) if tracked_quest_value is String or tracked_quest_value is StringName else ""
	if _metadata_ready:
		_finish_profile_load()

func _finish_profile_load() -> void:
	_build_quest_cards()
	_refresh_tracked_quest_from_pool()
	_update_tracked_quest_name()
	_populate_board_selector()

func _connect_quest_pool_signals() -> void:
	var quest_pool: Variant = _get_game_quest_pool()
	if quest_pool == null:
		return
	var tracked_callback: Callable = Callable(self, "_on_quest_tracked")
	if quest_pool.has_signal("QuestTracked") and not quest_pool.is_connected("QuestTracked", tracked_callback):
		quest_pool.connect("QuestTracked", tracked_callback)
	var tracking_disabled_callback: Callable = Callable(self, "_on_quest_tracking_disabled")
	if quest_pool.has_signal("QuestTrackingDisabled") and not quest_pool.is_connected("QuestTrackingDisabled", tracking_disabled_callback):
		quest_pool.connect("QuestTrackingDisabled", tracking_disabled_callback)

func _refresh_tracked_quest_from_pool() -> void:
	var quest_pool: Variant = _get_game_quest_pool()
	if quest_pool != null:
		var tracked_quest: Variant = _resource_value(quest_pool, "TrackedQuest", null)
		_tracked_quest_id = str(_resource_value(tracked_quest, "ID", "")) if tracked_quest is Object and is_instance_valid(tracked_quest) else ""

func _on_quest_tracked(quest_resource: Variant) -> void:
	_tracked_quest_id = str(_resource_value(quest_resource, "ID", "")) if quest_resource is Object and is_instance_valid(quest_resource) else ""
	_update_tracked_quest_name()

func _on_quest_tracking_disabled() -> void:
	_tracked_quest_id = ""
	_update_tracked_quest_name()

func _build_quest_cards() -> void:
	_quest_cards.clear()
	var represented_entries: Dictionary = {}
	for quest_resource in _quest_resources:
		if quest_resource == null:
			continue
		var quest_id: String = str(_resource_value(quest_resource, "ID", ""))
		if quest_id.is_empty():
			continue
		var board_index: int = int(_resource_value(quest_resource, "QuestBoard", -1))
		var row: int = int(_resource_value(quest_resource, "Row", 0))
		var column: int = int(_resource_value(quest_resource, "Column", 0))
		var matching_indices: Array[int] = []
		for entry_index in _saved_quests.size():
			var saved_entry: Variant = _saved_quests[entry_index]
			if saved_entry is Dictionary and str(saved_entry.get("ID", "")) == quest_id:
				matching_indices.append(entry_index)
				represented_entries[entry_index] = true
		if matching_indices.is_empty():
			_quest_cards.append(_make_quest_card(quest_resource, -1, board_index, row, column, _default_quest_entry(quest_resource)))
		else:
			for entry_index in matching_indices:
				_quest_cards.append(_make_quest_card(quest_resource, entry_index, board_index, row, column, _saved_quests[entry_index]))

	for entry_index in _saved_quests.size():
		if represented_entries.has(entry_index):
			continue
		_quest_cards.append(_make_quest_card(null, entry_index, -1, 0, entry_index, _saved_quests[entry_index]))

	if not _quests_value_is_array:
		_quest_cards.append(_make_quest_card(null, -2, -1, 0, _quest_cards.size(), _saved_quests_value))

func _make_quest_card(quest_resource: Variant, entry_index: int, board_index: int, row: int, column: int, entry: Variant) -> Dictionary:
	return {
		"resource": quest_resource,
		"entry_index": entry_index,
		"board_index": board_index,
		"row": row,
		"column": column,
		"entry": _copy_variant(entry),
		"dirty": false,
		"button": null,
		"search_match": false
	}

func _default_quest_entry(quest_resource: Variant) -> Dictionary:
	var completed: bool = false
	if quest_resource is Object and quest_resource.has_method("is_completed"):
		completed = bool(quest_resource.call("is_completed"))
	return {
		"ID": str(_resource_value(quest_resource, "ID", "")),
		"count": int(_resource_value(quest_resource, "_count", 0)),
		"completed": completed,
		"hidden": bool(_resource_value(quest_resource, "IsHidden", false))
	}

func _populate_board_selector() -> void:
	board_selector.clear()
	var available_board_indices: Dictionary = {}
	for quest_resource in _quest_resources:
		if quest_resource == null:
			continue
		var board_index: int = int(_resource_value(quest_resource, "QuestBoard", -1))
		if board_index >= 0 and board_index < _board_metadata.size():
			available_board_indices[board_index] = true
	var sorted_board_indices: Array[int] = []
	for board_index in _board_metadata.size():
		if available_board_indices.has(board_index) and _board_metadata[board_index] is Dictionary:
			sorted_board_indices.append(board_index)
	sorted_board_indices.sort_custom(func(first: int, second: int) -> bool:
		var first_sort: int = int(_board_metadata[first].get("sorting_id", first))
		var second_sort: int = int(_board_metadata[second].get("sorting_id", second))
		return first_sort < second_sort
	)
	for board_index in sorted_board_indices:
		var board: Dictionary = _board_metadata[board_index]
		var board_name: String = str(board.get("board_name", ""))
		if board_name.is_empty():
			continue
		var item_index: int = board_selector.item_count
		board_selector.add_item(_clean_board_title(str(board.get("ui_title", board_name))))
		board_selector.set_item_metadata(item_index, board_index)

	_update_reward_search_matches()
	if board_selector.item_count > 0:
		board_selector.select(0)
		_on_board_selected(0)
	else:
		_selected_board_index = -1
		_render_selected_board()

func _update_reward_search_matches() -> void:
	var matching_board_indices: Dictionary = {}
	var search_terms: PackedStringArray = _parse_reward_search_terms(_reward_search_query)
	for card in _quest_cards:
		var card_matches: bool = _quest_matches_reward_search(card, search_terms)
		card["search_match"] = card_matches
		if not card_matches:
			continue
		var quest_board_index: int = int(card.get("board_index", -1))
		if quest_board_index >= 0 and quest_board_index < _board_metadata.size():
			matching_board_indices[quest_board_index] = true
	for item_index in board_selector.item_count:
		var option_board_index: int = int(board_selector.get_item_metadata(item_index))
		var board: Dictionary = _board_by_index(option_board_index)
		var board_name: String = str(board.get("board_name", ""))
		if board_name.is_empty():
			continue
		var board_title: String = _clean_board_title(str(board.get("ui_title", board_name)))
		board_selector.set_item_text(item_index, board_title)
		var board_matches: bool = matching_board_indices.has(option_board_index)
		board_selector.set_item_icon(item_index, _board_search_icon if board_matches else null)
		board_selector.get_popup().set_item_icon_modulate(item_index, QUEST_SEARCH_HIGHLIGHT_COLOR if board_matches else Color.WHITE)
	for card in _quest_cards:
		var search_marker: Variant = card.get("search_marker")
		if is_instance_valid(search_marker):
			search_marker.visible = bool(card.get("search_match", false))

func _create_board_search_icon() -> Texture2D:
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	return ImageTexture.create_from_image(image)

func _parse_reward_search_terms(query: String) -> PackedStringArray:
	var search_terms := PackedStringArray()
	for term in query.split("+"):
		var trimmed_term: String = term.strip_edges().to_lower()
		if not trimmed_term.is_empty():
			search_terms.append(trimmed_term)
	return search_terms

func _quest_matches_reward_search(card: Dictionary, search_terms: PackedStringArray) -> bool:
	if search_terms.is_empty() or _is_card_completed(card):
		return false
	var quest_resource: Variant = card.get("resource")
	if quest_resource == null:
		return false
	if quest_resource is Object and not is_instance_valid(quest_resource):
		return false
	var reward_text := PackedStringArray()
	var unlocks: String = str(_resource_value(quest_resource, "Unlocks", ""))
	if not unlocks.is_empty():
		reward_text.append(unlocks)
	var gold_reward: int = int(_resource_value(quest_resource, "GoldReward", 0))
	if gold_reward > 0:
		reward_text.append("Gold: %d" % gold_reward)
	var artifact_reward: String = str(_resource_value(quest_resource, "ArtifactReward", ""))
	if not artifact_reward.is_empty():
		reward_text.append("Artifact: %s" % artifact_reward)
	var required_character_name: String = _required_character_display_name(quest_resource)
	if not required_character_name.is_empty():
		reward_text.append(required_character_name)
	var searchable_text: String = "\n".join(reward_text).to_lower()
	for term in search_terms:
		if searchable_text.contains(term):
			return true
	return false

func _clean_board_title(title: String) -> String:
	var tag_pattern := RegEx.new()
	tag_pattern.compile("\\[/?[A-Za-z][^\\]]*\\]")
	return tag_pattern.sub(title, "", true).strip_edges()

func _on_board_selected(option_index: int) -> void:
	if option_index < 0 or option_index >= board_selector.item_count:
		return
	_selected_board_index = int(board_selector.get_item_metadata(option_index))
	_render_selected_board()

func _board_by_index(board_index: int) -> Dictionary:
	if board_index < 0 or board_index >= _board_metadata.size():
		return {}
	var board: Variant = _board_metadata[board_index]
	return board if board is Dictionary else {}

func _update_tracked_quest_name() -> void:
	var tracked_id: String = _tracked_quest_id
	if tracked_id.is_empty():
		tracked_quest_name.text = "None"
	else:
		tracked_quest_name.text = "Unknown quest: %s" % tracked_id
		for quest_resource in _quest_resources:
			if quest_resource == null:
				continue
			var quest_id: String = str(_resource_value(quest_resource, "ID", ""))
			if quest_id != tracked_id:
				continue
			tracked_quest_name.text = _quest_display_name(quest_resource)
			break
	_update_tracked_quest_markers()
	tracked_quest_changed.emit(tracked_id)

func _quest_display_name(quest_resource: Variant) -> String:
	var quest_id: String = str(_resource_value(quest_resource, "ID", ""))
	var quest_name: String = str(_resource_value(quest_resource, "Name", quest_id))
	if quest_name.is_empty():
		quest_name = quest_id if not quest_id.is_empty() else "Quest"
	return quest_name

func _quest_id_for_card(card: Dictionary) -> String:
	var entry: Variant = card.get("entry")
	if entry is Dictionary:
		var saved_id: String = str(entry.get("ID", ""))
		if not saved_id.is_empty():
			return saved_id
	return str(_resource_value(card.get("resource"), "ID", ""))

func _is_card_tracked(card: Dictionary) -> bool:
	return not _tracked_quest_id.is_empty() and _quest_id_for_card(card) == _tracked_quest_id

func _update_tracked_quest_markers() -> void:
	for card in _quest_cards:
		var marker: Variant = card.get("tracked_marker")
		if is_instance_valid(marker):
			marker.visible = _is_card_tracked(card)

func _set_tracked_quest(quest_id: String, card: Dictionary) -> void:
	if quest_id.is_empty() or quest_id == _tracked_quest_id or _is_card_completed(card):
		return
	var quest_resource: Variant = card.get("resource")
	var quest_pool: Variant = _get_game_quest_pool()
	if not quest_resource is Object or quest_pool == null or not quest_pool.has_method("track_quest"):
		return
	quest_pool.call("track_quest", quest_resource)

func track_quest_by_id(quest_id: String) -> void:
	if quest_id.is_empty():
		return
	for card in _quest_cards:
		if _quest_id_for_card(card) != quest_id:
			continue
		if _is_card_completed(card):
			continue
		_set_tracked_quest(quest_id, card)
		return

func _clear_tracked_quest() -> void:
	if _tracked_quest_id.is_empty():
		return
	var quest_pool: Variant = _get_game_quest_pool()
	if quest_pool == null or not quest_pool.has_method("track_quest"):
		return
	quest_pool.call("track_quest", null)

func _is_card_completed(card: Dictionary) -> bool:
	var entry: Variant = card.get("entry")
	return not entry is Dictionary or bool(entry.get("completed", false))

func _render_selected_board() -> void:
	quest_grid.add_theme_constant_override("h_separation", 0)
	quest_grid.add_theme_constant_override("v_separation", 0)
	for child in quest_grid.get_children():
		quest_grid.remove_child(child)
		child.queue_free()

	var board_cards: Array[Dictionary] = []
	for card in _quest_cards:
		if int(card["board_index"]) == _selected_board_index:
			board_cards.append(card)
	if board_cards.is_empty():
		quest_grid.columns = 1
		return

	var min_row: int = int(board_cards[0]["row"])
	var min_column: int = int(board_cards[0]["column"])
	var max_row: int = min_row
	var max_column: int = min_column
	if _selected_board_index < 0:
		for card_index in board_cards.size():
			board_cards[card_index]["row"] = 0
			board_cards[card_index]["column"] = card_index
		min_row = 0
		min_column = 0
		max_column = board_cards.size() - 1
	else:
		for card in board_cards:
			min_row = mini(min_row, int(card["row"]))
			min_column = mini(min_column, int(card["column"]))
			max_row = maxi(max_row, int(card["row"]))
			max_column = maxi(max_column, int(card["column"]))

	quest_grid.columns = maxi(1, max_column - min_column + 1)
	var cards_by_position: Dictionary = {}
	for card in board_cards:
		var position_key: Vector2i = Vector2i(int(card["column"]), int(card["row"]))
		if not cards_by_position.has(position_key):
			cards_by_position[position_key] = []
		cards_by_position[position_key].append(card)

	for row in range(min_row, max_row + 1):
		for column in range(min_column, max_column + 1):
			var cell := VBoxContainer.new()
			cell.custom_minimum_size = QUEST_CELL_SIZE
			cell.add_theme_constant_override("separation", 0)
			quest_grid.add_child(cell)
			var position_key: Vector2i = Vector2i(column, row)
			if cards_by_position.has(position_key):
				for card in cards_by_position[position_key]:
					cell.add_child(_create_quest_button(card))

func _create_quest_button(card: Dictionary) -> TextureButton:
	var button := TextureButton.new()
	button.custom_minimum_size = QUEST_CELL_SIZE
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_ALL
	var entry: Variant = card.get("entry")
	var can_toggle: bool = entry is Dictionary
	var completed: bool = bool(entry.get("completed", false)) if can_toggle else false
	button.button_pressed = completed
	button.disabled = not can_toggle
	button.texture_normal = _quest_icon(card.get("resource"))
	button.texture_pressed = button.texture_normal
	button.texture_hover = button.texture_normal
	button.texture_disabled = button.texture_normal
	button.modulate = _completion_modulate(completed)
	button.toggled.connect(_on_quest_toggled.bind(card))
	button.gui_input.connect(_on_quest_button_gui_input.bind(card))
	button.mouse_entered.connect(_show_quest_tooltip_for_card.bind(card, button))
	button.mouse_exited.connect(_hide_quest_tooltip)
	var tracked_marker := Panel.new()
	tracked_marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tracked_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tracked_marker.visible = _is_card_tracked(card)
	var tracked_border := StyleBoxFlat.new()
	tracked_border.bg_color = Color.TRANSPARENT
	tracked_border.set_border_width_all(3)
	tracked_border.border_color = Color(1.0, 0.0, 0.0, 1.0)
	tracked_marker.add_theme_stylebox_override("panel", tracked_border)
	button.add_child(tracked_marker)
	var search_marker := Panel.new()
	search_marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	search_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	search_marker.visible = bool(card.get("search_match", false))
	var search_border := StyleBoxFlat.new()
	search_border.bg_color = Color.TRANSPARENT
	search_border.set_border_width_all(2)
	search_border.border_color = QUEST_SEARCH_HIGHLIGHT_COLOR
	search_marker.add_theme_stylebox_override("panel", search_border)
	button.add_child(search_marker)
	card["button"] = button
	card["tracked_marker"] = tracked_marker
	card["search_marker"] = search_marker
	return button

func _on_quest_button_gui_input(event: InputEvent, card: Dictionary) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse_event: InputEventMouseButton = event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_RIGHT or not mouse_event.pressed:
		return
	var quest_id: String = _quest_id_for_card(card)
	if quest_id.is_empty():
		return
	if _is_card_tracked(card):
		_clear_tracked_quest()
	else:
		_set_tracked_quest(quest_id, card)
	var button: Variant = card.get("button")
	if is_instance_valid(button):
		button.accept_event()

func _quest_tooltip(card: Dictionary) -> PackedStringArray:
	var quest_resource: Variant = card.get("resource")
	if quest_resource == null:
		var entry: Variant = card.get("entry")
		if entry is Dictionary:
			var quest_id: String = str(entry.get("ID", ""))
			var unmapped_quest_text: String = "Unmapped quest: %s" % quest_id if not quest_id.is_empty() else "Unmapped saved quest"
			return PackedStringArray([unmapped_quest_text])
		return PackedStringArray(["Unmapped saved quest"])
	var tooltip_sections := PackedStringArray()
	var description_parts: Dictionary = _split_quest_description(str(_resource_value(quest_resource, "Description", "")))
	var description: String = str(description_parts.get("description", ""))
	if not description.is_empty():
		tooltip_sections.append(description)
	var requirements: PackedStringArray = _quest_requirement_lines(quest_resource)
	var description_requirement: String = str(description_parts.get("requirement", ""))
	if not description_requirement.is_empty():
		requirements.append(description_requirement)
	if requirements.is_empty():
		requirements.append("None")
	tooltip_sections.append("[b]Requirements[/b]\n%s" % "\n".join(requirements))
	var reward_lines := PackedStringArray()
	var unlocks: String = str(_resource_value(quest_resource, "Unlocks", ""))
	if not unlocks.is_empty():
		reward_lines.append(unlocks)
	var gold_reward: int = int(_resource_value(quest_resource, "GoldReward", 0))
	if gold_reward > 0:
		reward_lines.append("[b]Gold:[/b] %d" % gold_reward)
	var artifact_reward: String = str(_resource_value(quest_resource, "ArtifactReward", ""))
	if not artifact_reward.is_empty():
		reward_lines.append("[b]Artifact:[/b] %s" % artifact_reward)
	if not reward_lines.is_empty():
		tooltip_sections.append("[b]Rewards[/b]\n%s" % "\n".join(reward_lines))
	return tooltip_sections

func _split_quest_description(description: String) -> Dictionary:
	description = description.strip_edges()
	var description_lines := description.split("\n")
	if not description_lines.is_empty() and description_lines[description_lines.size() - 1].strip_edges() == "*Quest can be completed on any stage.":
		description_lines.remove_at(description_lines.size() - 1)
		description = "\n".join(description_lines).strip_edges()
	var unchanged_description: Dictionary = {"description": description, "requirement": ""}
	var sentence_separator := RegEx.new()
	if sentence_separator.compile("[.!?]\\s+(?=[A-Za-z])") != OK:
		return unchanged_description
	for separator in sentence_separator.search_all(description):
		var first_sentence_end: int = separator.get_start() + 1
		var first_sentence: String = description.substr(0, first_sentence_end).strip_edges()
		if _ends_with_quest_description_abbreviation(first_sentence):
			continue
		var additional_requirement: String = description.substr(separator.get_end()).strip_edges()
		if additional_requirement.is_empty():
			continue
		if _is_generic_any_hall_requirement(additional_requirement):
			return {"description": first_sentence, "requirement": ""}
		return {"description": first_sentence, "requirement": additional_requirement}
	return unchanged_description

func _ends_with_quest_description_abbreviation(description: String) -> bool:
	var lowercase_description: String = description.to_lower()
	for abbreviation in QUEST_DESCRIPTION_ABBREVIATIONS:
		if lowercase_description.ends_with(abbreviation):
			return true
	return false

func _is_generic_any_hall_requirement(requirement: String) -> bool:
	var normalized_requirement: String = requirement.strip_edges().to_lower()
	normalized_requirement = normalized_requirement.trim_suffix(".").trim_suffix("!").trim_suffix("?")
	return normalized_requirement == "any hall"

func _quest_requirement_lines(quest_resource: Variant) -> PackedStringArray:
	var requirements := PackedStringArray()
	var character_name: String = _required_character_display_name(quest_resource)
	if not character_name.is_empty():
		requirements.append("Character: %s" % character_name)

	var world_enum: Dictionary = QuestPoolResource.WorldEnum
	var required_world: int = int(_resource_value(quest_resource, "RequiredWorld", world_enum.get("ANY", 0)))
	if required_world != int(world_enum.get("ANY", 0)):
		requirements.append("Hall: %s" % _world_display_name(required_world, world_enum))

	var required_artifact: String = str(_resource_value(quest_resource, "RequiredArtifact", ""))
	if not required_artifact.is_empty():
		requirements.append("Active artifact: %s" % _artifact_display_name(required_artifact))
	if bool(_resource_value(quest_resource, "RequiresAgony", false)):
		requirements.append("Agony mode enabled")
	var required_active_artifacts: int = int(_resource_value(quest_resource, "RequiredActiveArtifactCount", 0))
	if required_active_artifacts > 0:
		requirements.append("At least %d active artifacts" % required_active_artifacts)
	if bool(_resource_value(quest_resource, "MustHaveKillModeActive", false)):
		requirements.append("Kill Mode enabled")
	return requirements

func _required_character_display_name(quest_resource: Variant) -> String:
	var character_enum: Dictionary = QuestPoolResource.CharacterEnum
	var required_character: int = int(_resource_value(quest_resource, "RequiredCharacter", character_enum.get("ANY", 0)))
	if required_character == int(character_enum.get("ANY", 0)):
		return ""
	var character_name: String = ""
	var quest_pool: Variant = _get_game_quest_pool()
	if quest_pool != null and quest_pool.has_method("get_character_name_from_enum"):
		character_name = str(quest_pool.call("get_character_name_from_enum", required_character))
	if character_name.is_empty():
		character_name = _enum_display_name(character_enum, required_character)
	return character_name

func _world_display_name(world_enum_value: int, world_enum: Dictionary) -> String:
	var global_node: Node = get_node_or_null("/root/Global")
	if global_node != null:
		var worlds_pool: Variant = global_node.get("WorldsPool")
		if worlds_pool is Object:
			var worlds: Variant = worlds_pool.get("Worlds")
			if worlds is Array:
				for world_resource in worlds:
					if int(_resource_value(world_resource, "WorldEnum", -1)) == world_enum_value:
						var world_name: String = str(_resource_value(world_resource, "WorldName", ""))
						if not world_name.is_empty():
							return world_name
	return _enum_display_name(world_enum, world_enum_value)

func _artifact_display_name(artifact_id: String) -> String:
	var global_node: Node = get_node_or_null("/root/Global")
	if global_node != null:
		var artifact_pool: Variant = global_node.get("ArtifactPool")
		if artifact_pool is Object and artifact_pool.has_method("has_artifact_id") and artifact_pool.has_method("get_artifact_by_id") and artifact_pool.call("has_artifact_id", StringName(artifact_id)):
			var artifact_resource: Variant = artifact_pool.call("get_artifact_by_id", StringName(artifact_id))
			var artifact_name: String = str(_resource_value(artifact_resource, "Name", ""))
			if not artifact_name.is_empty():
				return artifact_name
	return artifact_id

func _enum_display_name(enum_values: Dictionary, enum_value: int) -> String:
	for enum_name in enum_values:
		if int(enum_values[enum_name]) == enum_value:
			return str(enum_name).capitalize().replace("_", " ")
	return str(enum_value)

func _show_quest_tooltip_for_card(card: Dictionary, quest_button: Control) -> void:
	var quest_resource: Variant = card.get("resource")
	var has_resource: bool = quest_resource != null
	quest_tooltip_title.text = _quest_display_name(quest_resource) if has_resource else "Quest details unavailable"
	quest_tooltip_title.self_modulate = Color.YELLOW if has_resource else Color(1.0, 1.0, 1.0, 0.5)
	quest_tooltip_frame.self_modulate = quest_tooltip_title.self_modulate
	quest_tooltip_content.self_modulate.a = 1.0 if has_resource else 0.5
	_set_quest_tooltip_content(_quest_tooltip(card))
	_hovered_quest_button = quest_button
	quest_tooltip_popup.visible = true

func _set_quest_tooltip_content(sections: PackedStringArray) -> void:
	for child in quest_tooltip_content.get_children():
		quest_tooltip_content.remove_child(child)
		child.queue_free()
	for section_index in range(sections.size()):
		if section_index > 0:
			var separator := HSeparator.new()
			separator.custom_minimum_size = Vector2(0.0, 12.0)
			separator.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			separator.mouse_filter = Control.MOUSE_FILTER_IGNORE
			quest_tooltip_content.add_child(separator)
		var section_label := RichTextLabel.new()
		section_label.bbcode_enabled = true
		section_label.fit_content = true
		section_label.scroll_active = false
		section_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		section_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		section_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		section_label.add_theme_font_size_override("normal_font_size", 14)
		section_label.text = "[center]%s[/center]" % sections[section_index]
		quest_tooltip_content.add_child(section_label)
	quest_tooltip_layout.queue_sort()
	call_deferred("_resize_quest_tooltip")

func _resize_quest_tooltip() -> void:
	await get_tree().process_frame
	if not quest_tooltip_popup.visible:
		return
	var required_height: float = quest_tooltip_layout.get_combined_minimum_size().y + 16.0
	quest_tooltip_popup.size.y = maxf(166.0, required_height)

func _position_quest_tooltip(mouse_position: Vector2) -> void:
	var viewport_rect: Rect2 = get_viewport_rect()
	var popup_position: Vector2 = mouse_position + Vector2(16.0, 16.0)
	if popup_position.x + quest_tooltip_popup.size.x > viewport_rect.end.x:
		popup_position.x = maxf(viewport_rect.position.x, mouse_position.x - quest_tooltip_popup.size.x - 16.0)
	if popup_position.y + quest_tooltip_popup.size.y > viewport_rect.end.y:
		popup_position.y = maxf(viewport_rect.position.y, mouse_position.y - quest_tooltip_popup.size.y - 16.0)
	quest_tooltip_popup.global_position = popup_position

func _hide_quest_tooltip() -> void:
	quest_tooltip_popup.visible = false
	_hovered_quest_button = null

func _quest_icon(quest_resource: Variant) -> Texture2D:
	var icon: Variant = _resource_value(quest_resource, "Icon", null) if quest_resource != null else null
	if icon is Texture2D:
		return icon
	if _fallback_quest_icon == null and ResourceLoader.exists(FALLBACK_QUEST_ICON_PATH):
		_fallback_quest_icon = load(FALLBACK_QUEST_ICON_PATH) as Texture2D
	return _fallback_quest_icon

func _completion_modulate(completed: bool) -> Color:
	return Color.WHITE if completed else INCOMPLETE_ICON_MODULATE

func _on_quest_toggled(completed: bool, card: Dictionary) -> void:
	var entry: Variant = card.get("entry")
	if not entry is Dictionary:
		return
	var updated_entry: Dictionary = entry.duplicate(true)
	updated_entry["completed"] = completed
	card["entry"] = updated_entry
	card["dirty"] = true
	var button: Variant = card.get("button")
	if is_instance_valid(button):
		button.modulate = _completion_modulate(completed)
	if completed and _is_card_tracked(card):
		_clear_tracked_quest()
	_update_reward_search_matches()

func apply_to_profile(data: Dictionary) -> void:
	if data == null:
		return
	var has_quest_edits: bool = false
	var updated_quests: Array = _saved_quests.duplicate(true)
	if not _quests_value_is_array:
		updated_quests.append(_copy_variant(_saved_quests_value))
	for card in _quest_cards:
		if not bool(card.get("dirty", false)):
			continue
		has_quest_edits = true
		var entry_index: int = int(card.get("entry_index", -1))
		if entry_index >= 0 and entry_index < updated_quests.size():
			updated_quests[entry_index] = _copy_variant(card.get("entry"))
		else:
			updated_quests.append(_copy_variant(card.get("entry")))
	if has_quest_edits:
		set_profile_value(data, "Quests", updated_quests)

func _resource_value(resource: Variant, property_name: String, fallback: Variant) -> Variant:
	if resource is Object:
		var value: Variant = resource.get(property_name)
		return fallback if value == null else value
	if resource is Dictionary:
		return resource.get(property_name, fallback)
	return fallback

func _copy_variant(value: Variant) -> Variant:
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value
