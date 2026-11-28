extends "res://dlcs/dlc_saveeditor/section_tab.gd"

signal track_quest_requested(quest_id: String)

const POTION_STASH_SYNC = preload("res://dlcs/dlc_saveeditor/potion_stash_sync.gd")
const BLESSING_ENTRY_SCENE = preload("res://dlcs/dlc_saveeditor/blessing_list_entry.tscn")
const POTION_COUNT_ENTRY_SCENE = preload("res://dlcs/dlc_saveeditor/potion_count_entry.tscn")
const INGREDIENT_ENTRY_SCENE = preload("res://dlcs/dlc_saveeditor/ingredient_list_entry.tscn")

@onready var blessings_container: VBoxContainer = $VBox/ContentSplit/BlessingsSection/BlessingsScroll/BlessingsContainer
@onready var potions_container: GridContainer = $VBox/ContentSplit/RightSection/PotionsSection/PotionsScroll/PotionsContainer
@onready var ingredients_container: GridContainer = $VBox/ContentSplit/RightSection/IngredientsSection/IngredientsScroll/IngredientsContent/IngredientsContainer

var _potion_editors: Dictionary = {}
var _potion_entries: Dictionary = {}
var _ingredient_entries: Dictionary = {}
var _ingredient_editors: Dictionary = {}
var _blessing_metadata: Dictionary = {}
var _blessing_order: Array[String] = []
var _quest_display_names: Dictionary = {}
var _blessing_rows: Dictionary = {}
var _saved_blessings: Variant = {}
var _completed_quest_ids: Dictionary = {}
var _ingredient_metadata: Dictionary = {}
var _ingredient_order: Array[int] = []
var _saved_ingredients: Variant = []
var _ingredient_catalog_error: String = ""
var _tracked_quest_id: String = ""
var _quest_board_metadata: Array = []
var _metadata_override: bool = false
var _potion_resource_source: Array = []
var _potion_resource_source_overridden: bool = false
var _metadata_ready: bool = false
var _profile_loaded: bool = false
var _pending_profile_data: Dictionary = {}

func _ready() -> void:
	if not _metadata_override:
		var global_node: Node = get_node_or_null("/root/Global")
		if global_node != null and global_node.has_method("awaitInitialization"):
			await global_node.call("awaitInitialization")
		_load_resource_metadata()
	_setup_potion_fields()
	_configure_potion_entries()
	_configure_ingredient_entries()
	_metadata_ready = true
	if _profile_loaded:
		_load_potion_counts(_pending_profile_data)
		_populate_ingredients()
		_populate_blessings()

func set_blessing_metadata_source(blessings: Array, ingredients: Array, quests: Array = [], quest_boards: Array = []) -> void:
	_metadata_override = true
	_blessing_metadata.clear()
	_blessing_order.clear()
	_quest_display_names.clear()
	_ingredient_metadata.clear()
	_ingredient_order.clear()
	_ingredient_catalog_error = ""
	_quest_board_metadata = quest_boards.duplicate(true)
	for blessing_resource in blessings:
		_register_blessing_metadata(blessing_resource)
	for quest_resource in quests:
		_register_quest_metadata(quest_resource)
	var invalid_ingredient_count: int = 0
	for ingredient_resource in ingredients:
		if not _register_ingredient_metadata(ingredient_resource):
			invalid_ingredient_count += 1
	_ingredient_order.sort()
	if invalid_ingredient_count > 0:
		_report_ingredient_catalog_error(["%d supplied ingredient resource(s) had invalid or duplicate metadata." % invalid_ingredient_count])
	if _metadata_ready:
		_configure_ingredient_entries()
		if _profile_loaded:
			_populate_ingredients()
			_populate_blessings()

func set_potion_resource_source(potions: Array) -> void:
	_potion_resource_source_overridden = true
	_potion_resource_source = potions.duplicate()
	if is_node_ready():
		_configure_potion_entries()

func load_from_profile(data: Dictionary) -> void:
	_profile_loaded = true
	_pending_profile_data = data
	_saved_blessings = get_profile_value(data, "Blessings", {})
	_saved_ingredients = get_profile_value(data, "Ingredients", [])
	_completed_quest_ids = _get_completed_quest_ids(get_profile_value(data, "Quests", []))
	_load_potion_counts(data)
	if _metadata_ready:
		_populate_ingredients()
		_populate_blessings()

func refresh_completed_quest_state(quest_data: Variant) -> void:
	_completed_quest_ids = _get_completed_quest_ids(quest_data)
	if _metadata_ready and _profile_loaded:
		_populate_blessings()

func _load_potion_counts(data: Dictionary) -> void:
	for potion_key in _potion_editors:
		var potion_editor: SpinBox = _potion_editors[potion_key] as SpinBox
		var potion_count: Variant = get_profile_value(data, potion_key, 0)
		potion_editor.value = float(potion_count) if typeof(potion_count) == TYPE_INT or typeof(potion_count) == TYPE_FLOAT else 0.0

func get_potion_profile_keys() -> Array[String]:
	var field_keys: Array[String] = []
	for potion_resource in _get_potion_resources():
		var field_key: String = str(_resource_value(potion_resource, "AmountProfileFieldName", ""))
		if field_key.is_empty() or field_keys.has(field_key):
			continue
		field_keys.append(field_key)
	return field_keys

func apply_to_profile(data: Dictionary) -> void:
	if data == null:
		return
	set_profile_value(data, "Ingredients", _get_edited_ingredients())
	for potion_key in _potion_editors:
		var potion_editor: SpinBox = _potion_editors[potion_key] as SpinBox
		set_profile_value(data, potion_key, int(potion_editor.value))
	var saved_stash: Variant = data.get("ItemStash", null)
	if saved_stash is Array:
		var synchronized_stash: Array = _synchronize_stash(data, saved_stash)
		if synchronized_stash != saved_stash:
			data["ItemStash"] = synchronized_stash

func _setup_potion_fields() -> void:
	_potion_editors.clear()
	_potion_entries.clear()
	for potion_resource in _get_potion_resources():
		var field_key: String = str(_resource_value(potion_resource, "AmountProfileFieldName", ""))
		if field_key.is_empty() or _potion_editors.has(field_key):
			continue
		var entry: Control = POTION_COUNT_ENTRY_SCENE.instantiate() as Control
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		potions_container.add_child(entry)
		entry.call("configure", field_key, null)
		var editor: SpinBox = entry.get_node("%Count") as SpinBox
		_potion_editors[field_key] = editor
		_potion_entries[field_key] = entry

func _configure_potion_entries() -> void:
	var potion_resources: Array = _get_potion_resources()
	var potion_by_profile_field: Dictionary = {}
	for potion_resource in potion_resources:
		var field_key: String = str(_resource_value(potion_resource, "AmountProfileFieldName", ""))
		if not field_key.is_empty() and not potion_by_profile_field.has(field_key):
			potion_by_profile_field[field_key] = potion_resource
	for field_key in _potion_entries:
		var entry: Control = _potion_entries[field_key] as Control
		var potion_resource: Variant = potion_by_profile_field.get(field_key, null)
		var item_resource: Variant = _resource_value(potion_resource, "ItemRes", null)
		var display_name: String = str(_resource_value(item_resource, "Name", ""))
		if display_name.is_empty():
			display_name = str(_resource_value(potion_resource, "PotionName", ""))
		if display_name.is_empty():
			display_name = field_key
		var bottle_icon: Texture2D = _resource_value(item_resource, "Icon", null) as Texture2D
		entry.call("configure", display_name, bottle_icon)

func _configure_ingredient_entries() -> void:
	for child in ingredients_container.get_children():
		ingredients_container.remove_child(child)
		child.queue_free()
	_ingredient_entries.clear()
	_ingredient_editors.clear()
	if not _ingredient_catalog_error.is_empty():
		return
	for ingredient_type in _ingredient_order:
		var ingredient_key: String = str(ingredient_type)
		var ingredient_resource: Variant = _ingredient_metadata[ingredient_key]
		var display_name: String = str(_resource_value(ingredient_resource, "IngredientName", "Ingredient"))
		var icon: Texture2D = _resource_value(ingredient_resource, "Icon", null) as Texture2D
		var entry: Control = INGREDIENT_ENTRY_SCENE.instantiate() as Control
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ingredients_container.add_child(entry)
		entry.call("configure", display_name, icon, false)
		_ingredient_entries[ingredient_key] = entry
		_ingredient_editors[ingredient_key] = entry as TextureButton

func _get_potion_resources() -> Array:
	if _potion_resource_source_overridden:
		return _potion_resource_source
	var global_node: Node = get_node_or_null("/root/Global")
	if global_node == null:
		return []
	var potion_pool: Variant = global_node.get("PotionsPool")
	if not potion_pool is Object:
		return []
	var potion_resources: Variant = potion_pool.get("PotionResources")
	return potion_resources if potion_resources is Array else []

func _load_resource_metadata() -> void:
	var global_node: Node = get_node_or_null("/root/Global")
	if global_node != null:
		var blessing_pool: Variant = global_node.get("ShrineBlessingPool")
		if blessing_pool != null:
			var blessing_resources: Variant = blessing_pool.get("Blessings")
			if blessing_resources is Array:
				for blessing_resource in blessing_resources:
					_register_blessing_metadata(blessing_resource)
		var quest_pool: Variant = global_node.get("QuestPool")
		if quest_pool != null and quest_pool.has_method("get_all_quests"):
			var quest_boards: Variant = quest_pool.get("QuestBoards")
			if quest_boards is Array:
				_quest_board_metadata = quest_boards.duplicate(true)
			var quest_resources: Variant = quest_pool.call("get_all_quests")
			if quest_resources is Array:
				for quest_resource in quest_resources:
					_register_quest_metadata(quest_resource)

	_load_ingredient_catalog()

func _load_ingredient_catalog() -> void:
	_ingredient_metadata.clear()
	_ingredient_order.clear()
	var catalog_errors: Array[String] = []
	var ingredient_resource_script: Script = load("res://GameElements/Ingredients/IngredientResource.gd") as Script
	if ingredient_resource_script == null:
		_report_ingredient_catalog_error(["Could not load IngredientResource.gd for its enum definition."])
		return
	var ingredient_enum: Variant = ingredient_resource_script.get_script_constant_map().get("IngredientEnum", null)
	if not ingredient_enum is Dictionary or ingredient_enum.is_empty():
		_report_ingredient_catalog_error(["IngredientResource.gd does not expose a valid IngredientEnum."])
		return
	var expected_ingredient_ids: Dictionary = {}
	var ingredient_names: Array = ingredient_enum.keys()
	ingredient_names.sort()
	for ingredient_name in ingredient_names:
		var ingredient_id: Variant = ingredient_enum[ingredient_name]
		if typeof(ingredient_id) != TYPE_INT:
			catalog_errors.append("Ingredient enum entry %s does not have an integer ID." % ingredient_name)
			continue
		var ingredient_key: String = str(int(ingredient_id))
		expected_ingredient_ids[ingredient_key] = true
		var resource_path: String = "res://GameElements/Ingredients/IngRes_%s.tres" % ingredient_name
		var ingredient_resource: Resource = load(resource_path) as Resource
		if ingredient_resource == null:
			catalog_errors.append("Could not load %s." % resource_path)
			continue
		if not _register_ingredient_metadata(ingredient_resource):
			catalog_errors.append("%s has invalid or duplicate ingredient metadata." % resource_path)
	for expected_id in expected_ingredient_ids:
		if not _ingredient_metadata.has(expected_id):
			catalog_errors.append("No resource was loaded for ingredient enum ID %s." % expected_id)
	for ingredient_type in _ingredient_order:
		if not expected_ingredient_ids.has(str(ingredient_type)):
			catalog_errors.append("Ingredient resource ID %d is not defined by IngredientEnum." % ingredient_type)
	if _ingredient_metadata.is_empty():
		catalog_errors.append("No valid ingredient resources were found.")
	if not catalog_errors.is_empty():
		_report_ingredient_catalog_error(catalog_errors)
		return
	_ingredient_order.sort()

func _register_ingredient_metadata(ingredient_resource: Variant) -> bool:
	var ingredient_id: Variant = _resource_value(ingredient_resource, "IngredientType", null)
	var ingredient_name: Variant = _resource_value(ingredient_resource, "IngredientName", null)
	var ingredient_icon: Variant = _resource_value(ingredient_resource, "Icon", null)
	if typeof(ingredient_id) != TYPE_INT or int(ingredient_id) < 0:
		return false
	if typeof(ingredient_name) != TYPE_STRING or str(ingredient_name).strip_edges().is_empty():
		return false
	if not ingredient_icon is Texture2D:
		return false
	var ingredient_key: String = str(int(ingredient_id))
	if _ingredient_metadata.has(ingredient_key):
		return false
	_ingredient_order.append(int(ingredient_id))
	_ingredient_metadata[ingredient_key] = ingredient_resource
	return true

func _report_ingredient_catalog_error(errors: Array[String]) -> void:
	_ingredient_metadata.clear()
	_ingredient_order.clear()
	_ingredient_catalog_error = "Ingredient catalog unavailable: %s" % "; ".join(errors)
	push_error(_ingredient_catalog_error)

func _populate_ingredients() -> void:
	var has_ingredient_array: bool = _saved_ingredients is Array
	for ingredient_key in _ingredient_editors:
		var entry: Control = _ingredient_entries[ingredient_key] as Control
		entry.call("set_collected", has_ingredient_array and _saved_ingredients.has(int(ingredient_key)))

func _get_edited_ingredients() -> Variant:
	if not _saved_ingredients is Array:
		return _saved_ingredients
	var result: Array = []
	var original_known_ids: Dictionary = {}
	for ingredient_value in _saved_ingredients:
		var ingredient_key: String = _ingredient_metadata_key(ingredient_value)
		if ingredient_key.is_empty():
			result.append(ingredient_value)
			continue
		original_known_ids[ingredient_key] = true
		var editor: TextureButton = _ingredient_editors[ingredient_key] as TextureButton
		if editor.button_pressed:
			result.append(ingredient_value)
	for ingredient_type in _ingredient_order:
		var ingredient_key: String = str(ingredient_type)
		if original_known_ids.has(ingredient_key):
			continue
		var editor: TextureButton = _ingredient_editors[ingredient_key] as TextureButton
		if editor.button_pressed:
			result.append(ingredient_type)
	return result

func _ingredient_metadata_key(ingredient_value: Variant) -> String:
	if typeof(ingredient_value) != TYPE_INT:
		return ""
	var ingredient_key: String = str(ingredient_value)
	return ingredient_key if _ingredient_metadata.has(ingredient_key) else ""

func _register_blessing_metadata(blessing_resource: Variant) -> void:
	var blessing_id: String = str(_resource_value(blessing_resource, "ID", ""))
	if blessing_id.is_empty():
		return
	if not _blessing_metadata.has(blessing_id):
		_blessing_order.append(blessing_id)
	_blessing_metadata[blessing_id] = blessing_resource

func _register_quest_metadata(quest_resource: Variant) -> void:
	var quest_id: String = str(_resource_value(quest_resource, "ID", ""))
	if not quest_id.is_empty():
		_quest_display_names[quest_id] = _format_quest_display_name(quest_resource)

func _populate_blessings() -> void:
	for child in blessings_container.get_children():
		blessings_container.remove_child(child)
		child.queue_free()
	_blessing_rows.clear()
	var saved_blessings: Dictionary = _saved_blessings if _saved_blessings is Dictionary else {}
	for blessing_id in _blessing_order:
		var blessing_resource: Variant = _blessing_metadata[blessing_id]
		var saved_value: Variant = saved_blessings.get(blessing_id, 0) if _saved_blessings is Dictionary else null
		var unlock_quest_id: String = str(_resource_value(blessing_resource, "UnlockedByQuestID", ""))
		var is_numeric_value: bool = typeof(saved_value) == TYPE_INT or typeof(saved_value) == TYPE_FLOAT
		var has_saved_level: bool = saved_blessings.has(blessing_id) and is_numeric_value
		var is_unlocked: bool = unlock_quest_id.is_empty() or _completed_quest_ids.has(unlock_quest_id) or has_saved_level
		var locked_quest: String = ""
		if not is_unlocked:
			locked_quest = _quest_display_names.get(unlock_quest_id, "Unknown quest (%s)" % unlock_quest_id)
		var max_levels: int = int(_resource_value(blessing_resource, "NumberOfLevels", 0))
		_add_blessing_row(
			blessing_id,
			str(_resource_value(blessing_resource, "Name", blessing_id)),
			str(_resource_value(blessing_resource, "Description", "")),
			_resource_value(blessing_resource, "Icon", null) as Texture2D,
			int(saved_value) if is_numeric_value else 0,
			max_levels,
			_blessing_bonus_text(int(saved_value) if is_numeric_value else 0, blessing_resource),
			is_unlocked,
			"Locked — Unlock quest: %s" % locked_quest if not locked_quest.is_empty() else "",
			"" if is_numeric_value else _blessing_state_text(saved_value, true, blessing_resource),
			is_numeric_value,
			unlock_quest_id if not locked_quest.is_empty() else ""
		)
	for saved_id in saved_blessings:
		var blessing_id: String = str(saved_id)
		if _blessing_metadata.has(blessing_id):
			continue
		_add_blessing_row(
			blessing_id,
			"Unmapped blessing: %s" % blessing_id,
			"",
			null,
			0,
			0,
			"",
			true,
			"",
			_blessing_state_text(saved_blessings[saved_id], false, null),
			false
		)
	if not _saved_blessings is Dictionary:
		_add_blessing_row(
			"__saved_data__",
			"Saved Blessings data",
			"",
			null,
			0,
			0,
			"",
			true,
			"",
			_blessing_state_text(_saved_blessings, false, null),
			false
		)
	if _blessing_rows.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No blessings found."
		blessings_container.add_child(empty_label)

func _add_blessing_row(blessing_id: String, display_name: String, description: String, icon: Texture2D, current_level: int, max_levels: int, bonus_text: String, is_unlocked: bool, unlock_info: String, saved_state_text: String, show_rank: bool, required_quest_id: String = "") -> void:
	var entry: Control = BLESSING_ENTRY_SCENE.instantiate() as Control
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	blessings_container.add_child(entry)
	entry.call("configure", display_name, description, icon, current_level, max_levels, bonus_text, is_unlocked, unlock_info, saved_state_text, show_rank, required_quest_id)
	entry.connect("track_quest_requested", Callable(self, "_on_track_quest_requested"))
	entry.call("set_tracked", not _tracked_quest_id.is_empty() and required_quest_id == _tracked_quest_id)
	_blessing_rows[blessing_id] = {
		"row": entry,
		"entry": entry,
		"name": entry.get_node("%Name"),
		"state": entry.get_node("%TotalBonusLabel"),
		"quest": entry.get_node("%UnlockInfo"),
		"required_quest_id": required_quest_id
	}

func _on_track_quest_requested(quest_id: String) -> void:
	print("[Blessings] Track quest requested for: %s" % quest_id)
	track_quest_requested.emit(quest_id)

func set_tracked_quest_id(quest_id: String) -> void:
	_tracked_quest_id = quest_id
	for row in _blessing_rows.values():
		var entry: Variant = row.get("entry")
		if is_instance_valid(entry):
			entry.call("set_tracked", not _tracked_quest_id.is_empty() and str(row.get("required_quest_id", "")) == _tracked_quest_id)

func _blessing_bonus_text(current_level: int, blessing_resource: Variant) -> String:
	var modifier_values: Variant = _resource_value(blessing_resource, "LevelModifierValues", [])
	if not modifier_values is Array:
		return ""
	var total_bonus: float = 0.0
	for index in range(mini(maxi(current_level, 0), modifier_values.size())):
		total_bonus += float(modifier_values[index])
	var value_format: String = str(_resource_value(blessing_resource, "ValueFormat", "+%1.0f%s"))
	var value_suffix: String = str(_resource_value(blessing_resource, "ValueSuffix", "%"))
	return value_format % [total_bonus, value_suffix]

func _blessing_state_text(value: Variant, is_catalog_blessing: bool, blessing_resource: Variant) -> String:
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		var value_text: String = str(int(value)) if typeof(value) == TYPE_INT else str(value)
		if is_catalog_blessing:
			var max_levels: int = int(_resource_value(blessing_resource, "NumberOfLevels", 0))
			if max_levels > 0:
				return "Level %s / %d" % [value_text, max_levels]
			return "Level %s" % value_text
		return "Saved value: %s" % value_text
	if typeof(value) == TYPE_BOOL:
		return "Enabled" if value else "Disabled"
	if typeof(value) == TYPE_NIL:
		return "No saved value"
	return "Saved data retained (%s)" % type_string(typeof(value))

func _get_completed_quest_ids(quest_data: Variant) -> Dictionary:
	var completed_ids: Dictionary = {}
	if quest_data is Array:
		for quest_entry in quest_data:
			if quest_entry is Dictionary and bool(quest_entry.get("completed", false)):
				var quest_id: String = str(quest_entry.get("ID", ""))
				if not quest_id.is_empty():
					completed_ids[quest_id] = true
	return completed_ids

func _quest_display_name(quest_id: String) -> String:
	return str(_quest_display_names.get(quest_id, "Unknown quest (%s)" % quest_id))

func _format_quest_display_name(quest_resource: Variant) -> String:
	var quest_id: String = str(_resource_value(quest_resource, "ID", ""))
	var quest_name: String = str(_resource_value(quest_resource, "Name", "Unknown quest"))
	if quest_name.is_empty():
		quest_name = quest_id if not quest_id.is_empty() else "Unknown quest"
	var board_index: int = int(_resource_value(quest_resource, "QuestBoard", -1))
	if board_index < 0 or board_index >= _quest_board_metadata.size():
		return quest_name
	var board: Variant = _quest_board_metadata[board_index]
	if not board is Dictionary:
		return quest_name
	var board_title: String = _clean_board_title(str(board.get("ui_title", "")))
	if board_title.is_empty():
		board_title = str(board.get("board_name", ""))
	return "%s (%s)" % [quest_name, board_title] if not board_title.is_empty() else quest_name

func _clean_board_title(title: String) -> String:
	var tag_pattern := RegEx.new()
	tag_pattern.compile("\\[/?[A-Za-z][^\\]]*\\]")
	return tag_pattern.sub(title, "", true).strip_edges()

func _synchronize_stash(profile_data: Dictionary, stash_items: Array) -> Array:
	if _potion_resource_source_overridden:
		return POTION_STASH_SYNC.synchronize_stash(profile_data, stash_items, _potion_resource_source)
	return POTION_STASH_SYNC.synchronize_stash(profile_data, stash_items)

func _resource_value(resource: Variant, property_name: String, fallback: Variant) -> Variant:
	if resource is Object:
		var value: Variant = resource.get(property_name)
		return fallback if value == null else value
	if resource is Dictionary:
		return resource.get(property_name, fallback)
	return fallback
