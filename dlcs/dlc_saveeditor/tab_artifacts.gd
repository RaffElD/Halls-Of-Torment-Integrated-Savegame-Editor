extends "res://dlcs/dlc_saveeditor/section_tab.gd"

const ARTIFACT_GRID_CELL_SCENE: PackedScene = preload("res://UI/TormentArtifact_Gridcell.tscn")

@onready var artifact_grid: GridContainer = $VBox/ArtifactArea/Artifact_Selection_Area/Artifact_Selection/ArtifactContainer
@onready var selector: Control = $VBox/ArtifactArea/Artifact_Selection_Area/Selector
@onready var artifact_details_area: Control = $VBox/ArtifactArea/ArtifactDetailsArea
@onready var artifact_icon: TextureRect = $VBox/ArtifactArea/ArtifactDetailsArea/Artifact_Icon
@onready var artifact_name: Label = $VBox/ArtifactArea/ArtifactDetailsArea/Artifact_Name
@onready var artifact_state: Label = $VBox/ArtifactArea/ArtifactDetailsArea/Artifact_State
@onready var artifact_description: RichTextLabel = $VBox/ArtifactArea/ArtifactDetailsArea/Artifact_Description
@onready var extra_values_container: VBoxContainer = $VBox/ExtraValues
@onready var status_label: Label = $VBox/StatusLabel

var _typed_field_editor_script: Script
var _artifact_metadata: Dictionary = {}
var _artifact_order: Array[String] = []
var _artifact_rows: Dictionary = {}
var _artifact_unlocked_states: Dictionary = {}
var _displayed_artifact_id: String = ""
var _pending_profile_data: Dictionary = {}
var _original_artifacts: Variant = []
var _artifact_extras_editor: Control
var _artifact_extras_changed: bool = false
var _artifacts_changed: bool = false
var _metadata_override: bool = false
var _artifact_metadata_ready: bool = false
var _has_pending_profile_data: bool = false

func _ready() -> void:
	_typed_field_editor_script = load("res://dlcs/dlc_saveeditor/typed_field_editor.gd") as Script
	_create_extra_values_editor()
	if not _metadata_override:
		await _load_resource_metadata()
	_artifact_metadata_ready = true
	if _has_pending_profile_data:
		var pending_profile_data: Dictionary = _pending_profile_data
		_pending_profile_data = {}
		_has_pending_profile_data = false
		_populate_from_profile(pending_profile_data)

func set_artifact_metadata_source(artifacts: Array) -> void:
	_metadata_override = true
	_artifact_metadata.clear()
	_artifact_order.clear()
	for artifact_resource in artifacts:
		var artifact_id: String = str(_resource_value(artifact_resource, "ID", ""))
		if artifact_id.is_empty():
			continue
		var artifact_name: String = str(_resource_value(artifact_resource, "Name", artifact_id))
		_artifact_metadata[artifact_id] = {
			"name": artifact_name,
			"description": str(_resource_value(artifact_resource, "Description", "")),
			"icon": _resource_value(artifact_resource, "Icon", null)
		}
		if not _artifact_order.has(artifact_id):
			_artifact_order.append(artifact_id)

func load_from_profile(data: Dictionary) -> void:
	if data == null:
		status_label.text = "No profile data loaded."
		return
	if not _artifact_metadata_ready:
		_pending_profile_data = data
		_has_pending_profile_data = true
		return
	_populate_from_profile(data)

func _populate_from_profile(data: Dictionary) -> void:
	_original_artifacts = _copy_variant(get_profile_value(data, "Artifacts", []))
	_artifacts_changed = false
	_artifact_extras_changed = false
	_displayed_artifact_id = ""
	_clear_grid()
	for artifact_id in _ordered_artifact_ids():
		var is_unlocked: bool = _collection_has_id(_original_artifacts, artifact_id)
		_artifact_unlocked_states[artifact_id] = is_unlocked
		var cell: Control = _create_artifact_cell(artifact_id, is_unlocked)
		artifact_grid.add_child(cell)
		_artifact_rows[artifact_id] = cell
	_set_extra_editor_value(_non_id_values(_original_artifacts), "Other saved Artifacts values")
	_clear_artifact_details()
	status_label.text = "" if not _artifact_rows.is_empty() else "No artifacts found."

func apply_to_profile(data: Dictionary) -> void:
	if data == null:
		return
	if _artifacts_changed or _artifact_extras_changed:
		set_profile_value(data, "Artifacts", _build_artifact_collection())

func _create_extra_values_editor() -> void:
	var row := VBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extra_values_container.add_child(row)
	var label := Label.new()
	label.text = "Other saved Artifacts values"
	row.add_child(label)
	var value_editor: Control = _typed_field_editor_script.new() as Control
	value_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_editor.call("set_value", [], label.text)
	value_editor.value_changed.connect(_on_extra_values_changed)
	row.add_child(value_editor)
	_artifact_extras_editor = value_editor
	extra_values_container.visible = false

func _set_extra_editor_value(value: Array, label: String) -> void:
	if _artifact_extras_editor == null:
		return
	_artifact_extras_editor.call("set_value", value, label)
	extra_values_container.visible = not value.is_empty()

func _load_resource_metadata() -> void:
	var global_node: Node = get_node_or_null("/root/Global")
	if global_node == null:
		return
	if global_node.has_method("awaitInitialization"):
		await global_node.call("awaitInitialization")
	var artifact_pool: Variant = global_node.get("ArtifactPool")
	if artifact_pool == null:
		return
	var artifact_resources: Variant = artifact_pool.get("Artifacts")
	if artifact_resources is Array:
		set_artifact_metadata_source(artifact_resources)

func _ordered_artifact_ids() -> Array[String]:
	var artifact_ids: Array[String] = []
	var known_ids: Dictionary = {}
	for artifact_id in _artifact_order:
		if not known_ids.has(artifact_id):
			artifact_ids.append(artifact_id)
			known_ids[artifact_id] = true
	var unknown_ids: Array[String] = []
	for artifact_id in _collection_entries(_original_artifacts):
		if not _is_id_value(artifact_id):
			continue
		var artifact_key: String = str(artifact_id)
		if _artifact_metadata.has(artifact_key) or known_ids.has(artifact_key):
			continue
		unknown_ids.append(artifact_key)
		known_ids[artifact_key] = true
	unknown_ids.sort()
	artifact_ids.append_array(unknown_ids)
	return artifact_ids

func _create_artifact_cell(artifact_id: String, is_unlocked: bool) -> Control:
	var cell: Control = ARTIFACT_GRID_CELL_SCENE.instantiate() as Control
	var metadata: Dictionary = _artifact_metadata.get(artifact_id, {})
	var icon: TextureRect = cell.get_node("Icon") as TextureRect
	var icon_texture: Variant = metadata.get("icon", null)
	icon.texture = icon_texture if icon_texture is Texture2D else null
	cell.tooltip_text = str(metadata.get("name", "Unknown artifact"))
	cell.call("set_selection_active", is_unlocked)
	cell.connect("pressed", Callable(self, "_on_artifact_cell_pressed").bind(artifact_id))
	cell.connect("entered", Callable(self, "_on_artifact_cell_entered").bind(artifact_id))
	cell.connect("exited", Callable(self, "_on_artifact_cell_exited").bind(artifact_id))
	return cell

func _on_artifact_cell_pressed(cell: Control, artifact_id: String) -> void:
	var is_unlocked: bool = not bool(_artifact_unlocked_states.get(artifact_id, false))
	_artifact_unlocked_states[artifact_id] = is_unlocked
	_artifacts_changed = true
	if is_instance_valid(cell):
		cell.call("set_selection_active", is_unlocked)
	if artifact_details_area.visible and _displayed_artifact_id == artifact_id:
		artifact_state.text = "Unlocked" if is_unlocked else "Locked"

func _on_artifact_cell_entered(cell: Control, artifact_id: String) -> void:
	_show_artifact_details(artifact_id)
	selector.visible = true
	selector.global_position = cell.global_position - Vector2.ONE * 4.0

func _on_artifact_cell_exited(_cell: Control, _artifact_id: String) -> void:
	_clear_artifact_details()
	selector.visible = false

func _clear_artifact_details() -> void:
	_displayed_artifact_id = ""
	artifact_icon.texture = null
	artifact_name.text = ""
	artifact_state.text = ""
	artifact_description.text = "Hover over an artifact to see its details."

func _show_artifact_details(artifact_id: String) -> void:
	var metadata: Dictionary = _artifact_metadata.get(artifact_id, {})
	_displayed_artifact_id = artifact_id
	artifact_icon.texture = metadata.get("icon", null) as Texture2D
	artifact_name.text = str(metadata.get("name", "Unknown artifact"))
	artifact_state.text = "Unlocked" if bool(_artifact_unlocked_states.get(artifact_id, false)) else "Locked"
	artifact_description.text = str(metadata.get("description", "Artifact details are unavailable."))
	artifact_details_area.visible = true

func _on_extra_values_changed(_value: Variant) -> void:
	_artifact_extras_changed = true

func _build_artifact_collection() -> Variant:
	var original_entries: Array = _collection_entries(_original_artifacts)
	var extra_values: Array = _artifact_extras_editor.call("get_value")
	var result: Array = []
	var extra_index: int = 0
	var original_ids: Dictionary = {}
	for original_entry in original_entries:
		if _is_id_value(original_entry):
			var artifact_id: String = str(original_entry)
			original_ids[artifact_id] = true
			if bool(_artifact_unlocked_states.get(artifact_id, true)):
				result.append(_copy_variant(original_entry))
		else:
			if extra_index < extra_values.size():
				result.append(_copy_variant(extra_values[extra_index]))
			extra_index += 1
	while extra_index < extra_values.size():
		result.append(_copy_variant(extra_values[extra_index]))
		extra_index += 1
	for artifact_id in _artifact_rows:
		if not original_ids.has(artifact_id) and bool(_artifact_unlocked_states.get(artifact_id, false)):
			result.append(_new_id_value(artifact_id, original_entries))
	return _restore_collection_type(result, _original_artifacts)

func _collection_entries(value: Variant) -> Array:
	if value is Array or typeof(value) == TYPE_PACKED_STRING_ARRAY:
		var entries: Array = []
		for entry in value:
			entries.append(_copy_variant(entry))
		return entries
	return [value]

func _non_id_values(value: Variant) -> Array:
	var values: Array = []
	for entry in _collection_entries(value):
		if not _is_id_value(entry):
			values.append(_copy_variant(entry))
	return values

func _collection_has_id(value: Variant, artifact_id: String) -> bool:
	for entry in _collection_entries(value):
		if _is_id_value(entry) and str(entry) == artifact_id:
			return true
	return false

func _is_id_value(value: Variant) -> bool:
	return typeof(value) in [TYPE_STRING, TYPE_STRING_NAME]

func _new_id_value(artifact_id: String, original_entries: Array) -> Variant:
	for entry in original_entries:
		if typeof(entry) == TYPE_STRING_NAME:
			return StringName(artifact_id)
	return artifact_id

func _restore_collection_type(value: Array, original_value: Variant) -> Variant:
	if typeof(original_value) == TYPE_PACKED_STRING_ARRAY:
		return PackedStringArray(value)
	return value

func _clear_grid() -> void:
	for child in artifact_grid.get_children():
		child.queue_free()
	_artifact_rows.clear()
	_artifact_unlocked_states.clear()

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
	if typeof(value) == TYPE_PACKED_STRING_ARRAY:
		return value.duplicate()
	return value
