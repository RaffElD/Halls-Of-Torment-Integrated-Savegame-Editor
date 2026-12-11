extends "res://dlcs/dlc_saveeditor/section_tab.gd"

const POTION_STASH_SYNC = preload("res://dlcs/dlc_saveeditor/potion_stash_sync.gd")
const ITEM_STASH_NODE_SCENE: PackedScene = preload("res://UI/ItemStashNode.tscn")
const ITEM_CATEGORY_TAB_THEME: Theme = preload("res://UI/square_tab.tres")
const ALL_ITEM_SLOT_TYPE: int = -1
const ITEM_CATEGORY_ICON_PATHS: Dictionary = {
	"All": "res://Sprites/objects/stash_chest.png",
	"Head": "res://Sprites/Items/_placeholder/helmet.png",
	"Neck": "res://Sprites/Items/_placeholder/amulet.png",
	"Ring": "res://Sprites/Items/_placeholder/ring.png",
	"Body": "res://Sprites/Items/_placeholder/chest.png",
	"Feet": "res://Sprites/Items/_placeholder/boots.png",
	"Gloves": "res://Sprites/Items/_placeholder/gloves.png"
}

@onready var stash_grid: GridContainer = $VBox/Lists/StashSection/StashScroll/StashGrid
@onready var available_grid: GridContainer = $VBox/Lists/AvailableSection/AvailableScroll/AvailableGrid
@onready var item_search: LineEdit = $VBox/Header/ItemSearch
@onready var move_to_stash_button: Button = $VBox/Lists/MoveToStashButton
@onready var move_from_stash_button: Button = $VBox/Lists/MoveFromStashButton
@onready var item_type_tabs: HBoxContainer = $VBox/Header/ItemTypeTabs
@onready var description_popup: Control = $DescriptionPivot/Description
@onready var description_content: RichTextLabel = $DescriptionPivot/Description/ContentDescription
@onready var description_title: Label = $DescriptionPivot/Description/ContentDescription/ContentTitle
@onready var description_frame: NinePatchRect = $DescriptionPivot/Description/ContentDescription/NinePatchRect

var _item_display_names: Dictionary = {}
var _item_descriptions: Dictionary = {}
var _item_slot_types: Dictionary = {}
var _item_icons: Dictionary = {}
var _item_resources: Dictionary = {}
var _item_ids: Array[String] = []
var _resource_item_display_names: Dictionary = {}
var _resource_item_descriptions: Dictionary = {}
var _resource_item_slot_types: Dictionary = {}
var _resource_item_icons: Dictionary = {}
var _resource_item_resources: Dictionary = {}
var _resource_item_ids: Array[String] = []
var _item_slot_type_values: Array[int] = []
var _active_slot_type: int = -1
var _item_search_query: String = ""
var _stash_items: Array = []
var _selected_stash_entries: Array[Control] = []
var _selected_available_entries: Array[Control] = []
var _stash_is_editable: bool = true
var _stash_dirty: bool = false
var _metadata_override: bool = false
var _potion_resource_source: Array = []
var _potion_resource_source_overridden: bool = false
var _hovered_item_entry: Control

func _ready() -> void:
	if not _metadata_override:
		_load_item_metadata()
	_build_item_type_tabs()
	description_popup.visible = false
	move_to_stash_button.pressed.connect(_move_selected_to_stash)
	move_from_stash_button.pressed.connect(_move_selected_to_available)
	item_search.text_changed.connect(_on_item_search_text_changed)
	set_process_input(true)
	_refresh_grids()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and event.keycode == KEY_F:
		item_search.grab_focus()
		get_viewport().set_input_as_handled()

func _on_item_search_text_changed(query: String) -> void:
	_item_search_query = query
	_refresh_grids()

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		_hide_item_description()
		return

	var mouse_position: Vector2 = get_global_mouse_position()
	if _hovered_item_entry == null or not is_instance_valid(_hovered_item_entry):
		_hide_item_description()
		return
	if not _hovered_item_entry.get_global_rect().has_point(mouse_position):
		_hide_item_description()
		return
	_position_description_popup(mouse_position)

func set_item_metadata_source(items: Array) -> void:
	_metadata_override = true
	_resource_item_display_names.clear()
	_resource_item_descriptions.clear()
	_resource_item_slot_types.clear()
	_resource_item_icons.clear()
	_resource_item_resources.clear()
	_resource_item_ids.clear()
	for item_resource in items:
		var item_id: String = str(_resource_value(item_resource, "ItemID", ""))
		if item_id.is_empty():
			continue
		var item_name: String = str(_resource_value(item_resource, "Name", ""))
		if item_name.is_empty():
			item_name = "Unknown item"
		var item_description: String = str(_resource_value(item_resource, "Description", ""))
		var item_slot_type: Variant = _resource_value(item_resource, "SlotType", null)
		if not _resource_item_display_names.has(item_id):
			_resource_item_ids.append(item_id)
		_resource_item_display_names[item_id] = item_name
		_resource_item_descriptions[item_id] = item_description
		_resource_item_icons[item_id] = _resource_value(item_resource, "Icon", null)
		_resource_item_resources[item_id] = item_resource
		if item_slot_type != null:
			_resource_item_slot_types[item_id] = int(item_slot_type)
	_reset_item_catalog()

func set_potion_resource_source(potions: Array) -> void:
	_potion_resource_source_overridden = true
	_potion_resource_source = potions.duplicate()

func load_from_profile(data: Dictionary) -> void:
	if data == null:
		return
	_stash_dirty = false
	_reset_item_catalog()
	var saved_stash: Variant = get_profile_value(data, "ItemStash", [])
	_stash_is_editable = saved_stash is Array
	_stash_items = saved_stash.duplicate(true) if _stash_is_editable else []
	if _stash_is_editable:
		for entry in _stash_items:
			if _is_item_id(entry):
				_register_unmapped_item_id(str(entry))
		var synchronized_stash: Array = _synchronize_stash(data, _stash_items)
		_stash_dirty = synchronized_stash != _stash_items
		_stash_items = synchronized_stash
	_refresh_grids()

func apply_to_profile(data: Dictionary) -> void:
	if data == null or not _stash_is_editable:
		return
	var synchronized_stash: Array = _synchronize_stash(data, _stash_items)
	if synchronized_stash != _stash_items:
		_stash_dirty = true
	_stash_items = synchronized_stash
	if not _stash_dirty:
		return
	set_profile_value(data, "ItemStash", _stash_items.duplicate(true))

func _refresh_grids() -> void:
	_hide_item_description()
	_clear_grid(stash_grid)
	_clear_grid(available_grid)
	_selected_stash_entries.clear()
	_selected_available_entries.clear()
	if not _stash_is_editable:
		_update_move_buttons()
		return
	var search_terms: PackedStringArray = _parse_item_search_terms(_item_search_query)

	var stash_indexes_by_item_id: Dictionary = {}
	for stash_index in _stash_items.size():
		var entry: Variant = _stash_items[stash_index]
		if _is_item_id(entry):
			var item_id: String = str(entry)
			var stash_indexes: Array = stash_indexes_by_item_id.get(item_id, [])
			stash_indexes.append(stash_index)
			stash_indexes_by_item_id[item_id] = stash_indexes

	for item_id in _item_ids:
		if not _is_item_in_active_category(item_id) or not _matches_item_description_search(item_id, search_terms):
			continue
		for stash_index in stash_indexes_by_item_id.get(item_id, []):
			var item_entry: Control = _create_item_grid_entry(item_id, stash_index)
			stash_grid.add_child(item_entry)
			_initialize_grid_item_entry(item_entry)

	for item_id in _item_ids:
		if stash_indexes_by_item_id.has(item_id) or not _is_item_in_active_category(item_id) or not _matches_item_description_search(item_id, search_terms):
			continue
		var item_entry: Control = _create_item_grid_entry(item_id)
		available_grid.add_child(item_entry)
		_initialize_grid_item_entry(item_entry)
	_update_move_buttons()

func _clear_grid(grid: GridContainer) -> void:
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()

func _create_item_grid_entry(item_id: String, stash_index: int = -1) -> Control:
	var item_entry: Control = ITEM_STASH_NODE_SCENE.instantiate() as Control
	item_entry.set_meta("item_id", item_id)
	if stash_index >= 0:
		item_entry.set_meta("stash_index", stash_index)
	var item_icon: Variant = _item_icons.get(item_id, null)
	var icon_node: TextureRect = item_entry.get_node("IconMargins/Icon") as TextureRect
	if item_icon is Texture2D:
		icon_node.texture = item_icon
	var selection_marker := Panel.new()
	selection_marker.name = "SelectionMarker"
	selection_marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	selection_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selection_marker.visible = false
	var selection_style := StyleBoxFlat.new()
	selection_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	selection_style.set_border_width_all(3)
	selection_style.border_color = Color(1.0, 0.84, 0.52, 1.0)
	selection_marker.add_theme_stylebox_override("panel", selection_style)
	item_entry.add_child(selection_marker)
	item_entry.connect("pressed", Callable(self, "_on_grid_item_pressed").bind(item_entry))
	item_entry.connect("entered", Callable(self, "_on_grid_item_entered").bind(item_entry))
	item_entry.connect("exited", Callable(self, "_on_grid_item_exited").bind(item_entry))
	return item_entry

func _initialize_grid_item_entry(item_entry: Control) -> void:
	var item_resource: Variant = _item_resources.get(str(item_entry.get_meta("item_id", "")), null)
	if item_resource is ItemResource:
		item_entry.call("initialize", item_resource)

func _on_grid_item_pressed(_item_node: Control, item_entry: Control) -> void:
	var selected_entries: Array[Control] = _selected_stash_entries if item_entry.get_parent() == stash_grid else _selected_available_entries
	if selected_entries.has(item_entry):
		selected_entries.erase(item_entry)
	else:
		selected_entries.append(item_entry)
	(item_entry.get_node("SelectionMarker") as Panel).visible = selected_entries.has(item_entry)
	_update_move_buttons()

func _on_grid_item_entered(_item_node: Control, item_entry: Control) -> void:
	_hovered_item_entry = item_entry
	_show_item_description_for_entry(item_entry)

func _on_grid_item_exited(_item_node: Control, item_entry: Control) -> void:
	if _hovered_item_entry == item_entry:
		_hide_item_description()

func _move_selected_to_stash() -> void:
	if not _stash_is_editable:
		return
	if _selected_available_entries.is_empty():
		return
	for item_entry in _selected_available_entries:
		var item_id: String = str(item_entry.get_meta("item_id", ""))
		if not item_id.is_empty() and not _stash_contains_id(item_id):
			_stash_items.append(item_id)
	_stash_dirty = true
	_refresh_grids()

func _move_selected_to_available() -> void:
	if not _stash_is_editable:
		return
	if _selected_stash_entries.is_empty():
		return
	var stash_indexes: Array[int] = []
	for item_entry in _selected_stash_entries:
		var stash_index: int = int(item_entry.get_meta("stash_index", -1))
		if stash_index >= 0 and stash_index < _stash_items.size() and _is_item_id(_stash_items[stash_index]):
			stash_indexes.append(stash_index)
	if stash_indexes.is_empty():
		return
	stash_indexes.sort()
	stash_indexes.reverse()
	for stash_index in stash_indexes:
		_stash_items.remove_at(stash_index)
	_stash_dirty = true
	_refresh_grids()

func _build_item_type_tabs() -> void:
	for child in item_type_tabs.get_children():
		item_type_tabs.remove_child(child)
		child.queue_free()
	_item_slot_type_values.clear()
	var button_group := ButtonGroup.new()
	button_group.allow_unpress = false
	_add_item_filter_tab("All", "All items", ALL_ITEM_SLOT_TYPE, button_group)
	var slot_type_enum: Dictionary = ItemResource.ItemSlotType
	var slot_type_names: Array = slot_type_enum.keys()
	slot_type_names.sort_custom(_sort_item_slot_type_names)
	for slot_type_name in slot_type_names:
		var slot_type_label: String = str(slot_type_name)
		if slot_type_label in ["Bottle", "None"]:
			continue
		var slot_type: int = int(slot_type_enum[slot_type_name])
		_item_slot_type_values.append(slot_type)
		_add_item_filter_tab(slot_type_label, _item_category_label(slot_type_label), slot_type, button_group)
	_active_slot_type = ALL_ITEM_SLOT_TYPE

func _add_item_filter_tab(slot_type_name: String, tab_label: String, slot_type: int, button_group: ButtonGroup) -> void:
	var tab_button := Button.new()
	tab_button.name = "Filter_%s" % slot_type_name
	tab_button.set_meta("slot_type", slot_type)
	tab_button.custom_minimum_size = Vector2(50.0, 50.0)
	tab_button.focus_mode = Control.FOCUS_NONE
	tab_button.toggle_mode = true
	tab_button.button_group = button_group
	tab_button.theme = ITEM_CATEGORY_TAB_THEME
	tab_button.tooltip_text = tab_label
	tab_button.set_pressed_no_signal(slot_type == ALL_ITEM_SLOT_TYPE)
	var icon_node := TextureRect.new()
	icon_node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon_node.offset_left = 5.0
	icon_node.offset_top = 5.0
	icon_node.offset_right = -5.0
	icon_node.offset_bottom = -5.0
	icon_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var icon_path: String = str(ITEM_CATEGORY_ICON_PATHS.get(slot_type_name, ITEM_CATEGORY_ICON_PATHS["All"]))
	icon_node.texture = load(icon_path) as Texture2D
	tab_button.add_child(icon_node)
	tab_button.pressed.connect(_on_item_type_tab_pressed.bind(slot_type))
	item_type_tabs.add_child(tab_button)

func _sort_item_slot_type_names(first_name: String, second_name: String) -> bool:
	return int(ItemResource.ItemSlotType[first_name]) < int(ItemResource.ItemSlotType[second_name])

func _item_category_label(slot_type_name: String) -> String:
	match slot_type_name:
		"Head":
			return "Headwear"
		_:
			return slot_type_name

func _on_item_type_tab_pressed(slot_type: int) -> void:
	_active_slot_type = slot_type
	_refresh_grids()

func _parse_item_search_terms(query: String) -> PackedStringArray:
	var search_terms := PackedStringArray()
	for term in query.split("+"):
		var trimmed_term: String = term.strip_edges().to_lower()
		if not trimmed_term.is_empty():
			search_terms.append(trimmed_term)
	return search_terms

func _matches_item_description_search(item_id: String, search_terms: PackedStringArray) -> bool:
	if search_terms.is_empty():
		return true
	var description: String = str(_item_descriptions.get(item_id, "")).to_lower()
	for term in search_terms:
		if description.contains(term):
			return true
	return false

func _is_item_in_active_category(item_id: String) -> bool:
	var slot_type: int = int(_item_slot_types.get(item_id, _other_slot_type_value()))
	if _active_slot_type == ALL_ITEM_SLOT_TYPE:
		return _item_slot_type_values.has(slot_type)
	return slot_type == _active_slot_type

func _other_slot_type_value() -> int:
	return int(ItemResource.ItemSlotType.get("None", -1))

func _synchronize_stash(profile_data: Dictionary, stash_items: Array) -> Array:
	if _potion_resource_source_overridden:
		return POTION_STASH_SYNC.synchronize_stash(profile_data, stash_items, _potion_resource_source)
	return POTION_STASH_SYNC.synchronize_stash(profile_data, stash_items)

func _show_item_description_for_entry(item_entry: Control) -> void:
	if item_entry == null or not is_instance_valid(item_entry):
		_hide_item_description()
		return

	var item_id: String = str(item_entry.get_meta("item_id", ""))
	var item_name: String = _item_display_name(item_id)
	var item_description: String = str(_item_descriptions.get(item_id, "Item details are unavailable because this item is not in the loaded game data."))
	var has_resource: bool = _resource_item_display_names.has(item_id)

	var item_tint: Color = Color.YELLOW if has_resource else Color(1.0, 1.0, 1.0, 0.5)
	description_title.text = item_name
	description_title.self_modulate = item_tint
	description_frame.self_modulate = item_tint
	description_content.self_modulate.a = 1.0 if has_resource else 0.5
	description_content.text = "[center]%s[/center]" % item_description
	description_popup.visible = true
	_hovered_item_entry = item_entry

func _position_description_popup(mouse_position: Vector2) -> void:
	var viewport_rect: Rect2 = get_viewport_rect()
	var popup_position: Vector2 = mouse_position + Vector2(16.0, 16.0)
	if popup_position.x + description_popup.size.x > viewport_rect.end.x:
		popup_position.x = maxf(viewport_rect.position.x, mouse_position.x - description_popup.size.x - 16.0)
	if popup_position.y + description_popup.size.y > viewport_rect.end.y:
		popup_position.y = maxf(viewport_rect.position.y, mouse_position.y - description_popup.size.y - 16.0)
	description_popup.global_position = popup_position

func _hide_item_description() -> void:
	description_popup.visible = false
	_hovered_item_entry = null

func _update_move_buttons() -> void:
	move_to_stash_button.disabled = not _stash_is_editable or _selected_available_entries.is_empty()
	move_from_stash_button.disabled = not _stash_is_editable or _selected_stash_entries.is_empty()

func _stash_contains_id(item_id: String) -> bool:
	for entry in _stash_items:
		if _is_item_id(entry) and str(entry) == item_id:
			return true
	return false

func _is_item_id(value: Variant) -> bool:
	return value is String or value is StringName

func _reset_item_catalog() -> void:
	_item_ids = _resource_item_ids.duplicate()
	_item_display_names = _resource_item_display_names.duplicate()
	_item_descriptions = _resource_item_descriptions.duplicate()
	_item_slot_types = _resource_item_slot_types.duplicate()
	_item_icons = _resource_item_icons.duplicate()
	_item_resources = _resource_item_resources.duplicate()

func _register_unmapped_item_id(item_id: String) -> void:
	if _item_display_names.has(item_id):
		return
	_item_ids.append(item_id)
	_item_display_names[item_id] = "Unknown item"
	_item_descriptions[item_id] = "Item details are unavailable because this item is not in the loaded game data."
	_item_slot_types[item_id] = _other_slot_type_value()
	_item_icons[item_id] = null
	_item_resources[item_id] = null

func _load_item_metadata() -> void:
	var global_node: Node = get_node_or_null("/root/Global")
	if global_node == null:
		return
	var item_pool: Variant = global_node.get("ItemsPool")
	if item_pool == null:
		return
	var items: Variant = item_pool.get("Items")
	if items is Array:
		set_item_metadata_source(items)

func _item_display_name(item_id: Variant) -> String:
	var item_key: String = str(item_id)
	if _item_display_names.has(item_key):
		return str(_item_display_names[item_key])
	return "Unknown item"

func _resource_value(resource: Variant, property_name: String, fallback: Variant) -> Variant:
	if resource is Object:
		var value: Variant = resource.get(property_name)
		return fallback if value == null else value
	if resource is Dictionary:
		return resource.get(property_name, fallback)
	return fallback
