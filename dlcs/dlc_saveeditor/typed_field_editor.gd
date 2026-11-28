class_name TypedFieldEditor
extends VBoxContainer

signal value_changed(value: Variant)

var field_label: String = ""
var input_control: Control
var _value: Variant
var _nesting_depth: int = 0
var _value_label_resolver: Callable
var _field_label_resolver: Callable

func set_value(value: Variant, label: String = "", nesting_depth: int = -1, value_label_resolver: Callable = Callable(), field_label_resolver: Callable = Callable()) -> void:
	if not label.is_empty():
		field_label = label
	if nesting_depth >= 0:
		_nesting_depth = nesting_depth
	_value_label_resolver = value_label_resolver
	_field_label_resolver = field_label_resolver
	_value = _duplicate_variant(value)
	_rebuild()

func get_value() -> Variant:
	return _duplicate_variant(_value)

func _rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	input_control = null

	if not field_label.is_empty():
		var title := Label.new()
		title.text = field_label
		add_child(title)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(body)

	match typeof(_value):
		TYPE_BOOL:
			_render_boolean(body)
		TYPE_INT:
			_render_number(body, true)
		TYPE_FLOAT:
			_render_number(body, false)
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			_render_text(body, typeof(_value))
		TYPE_DICTIONARY:
			_render_dictionary(body)

func _render_boolean(body: VBoxContainer) -> void:
	var check := CheckBox.new()
	check.text = "Enabled"
	check.button_pressed = _value
	check.toggled.connect(_on_boolean_toggled)
	input_control = check
	body.add_child(check)

func _render_number(body: VBoxContainer, is_integer: bool) -> void:
	var spin := SpinBox.new()
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.allow_greater = true
	spin.allow_lesser = true
	spin.min_value = -1000000000.0
	spin.max_value = 1000000000.0
	spin.step = 1.0 if is_integer else 0.01
	spin.rounded = is_integer
	spin.value = float(_value)
	spin.value_changed.connect(_on_number_changed.bind(is_integer))
	input_control = spin
	body.add_child(spin)

func _render_text(body: VBoxContainer, value_type: int) -> void:
	var line := LineEdit.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.text = str(_value)
	line.text_changed.connect(_on_text_changed.bind(value_type))
	input_control = line
	body.add_child(line)

func _render_dictionary(body: VBoxContainer) -> void:
	var dictionary_value: Dictionary = _value
	var entry_index: int = 0
	for key in dictionary_value.keys():
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body.add_child(row)

		var nested_editor: Control = get_script().new() as Control
		nested_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nested_editor.call("set_value", dictionary_value[key], _resolved_field_label(key, entry_index, dictionary_value[key]), _nesting_depth + 1, _value_label_resolver, _field_label_resolver)
		nested_editor.connect("value_changed", _on_dictionary_value_changed.bind(key))
		row.add_child(nested_editor)

		var remove_button := Button.new()
		remove_button.text = "Remove"
		remove_button.pressed.connect(_on_remove_dictionary_entry.bind(key))
		row.add_child(remove_button)
		entry_index += 1

	var add_button := Button.new()
	add_button.text = "Add field"
	add_button.pressed.connect(_on_add_dictionary_entry)
	body.add_child(add_button)

func _on_boolean_toggled(new_value: bool) -> void:
	_value = new_value
	_emit_value_changed()

func _on_number_changed(new_value: float, is_integer: bool) -> void:
	_value = roundi(new_value) if is_integer else new_value
	_emit_value_changed()

func _on_text_changed(new_text: String, value_type: int) -> void:
	match value_type:
		TYPE_STRING:
			_value = new_text
		TYPE_STRING_NAME:
			_value = StringName(new_text)
		TYPE_NODE_PATH:
			_value = NodePath(new_text)
	_emit_value_changed()

func _on_dictionary_value_changed(new_value: Variant, key: Variant) -> void:
	if not (_value is Dictionary) or not _value.has(key):
		return
	var updated: Dictionary = _value.duplicate(true)
	updated[key] = _duplicate_variant(new_value)
	_value = updated
	_emit_value_changed()

func _on_add_dictionary_entry() -> void:
	var updated: Dictionary = _value.duplicate(true)
	var new_key: String = "New Field"
	var suffix: int = 2
	while updated.has(new_key):
		new_key = "New Field %d" % suffix
		suffix += 1
	updated[new_key] = null
	_replace_value_and_rebuild(updated)

func _on_remove_dictionary_entry(key: Variant) -> void:
	if not (_value is Dictionary) or not _value.has(key):
		return
	var updated: Dictionary = _value.duplicate(true)
	updated.erase(key)
	_replace_value_and_rebuild(updated)

func _on_replacement_type_selected(index: int, selector: OptionButton) -> void:
	if index <= 0:
		return
	var selected_type: int = int(selector.get_item_metadata(index))
	_replace_value_and_rebuild(_default_value(selected_type))

func _replace_value_and_rebuild(value: Variant) -> void:
	_value = _duplicate_variant(value)
	_emit_value_changed()
	_rebuild()

func _emit_value_changed() -> void:
	value_changed.emit(_duplicate_variant(_value))

func _dictionary_entry_label(key: Variant, index: int) -> String:
	match typeof(key):
		TYPE_STRING, TYPE_STRING_NAME, TYPE_INT, TYPE_FLOAT, TYPE_BOOL:
			return str(key)
		_:
			return "Entry %d" % (index + 1)

func _resolved_field_label(key: Variant, index: int, value: Variant) -> String:
	var label: String = _dictionary_entry_label(key, index)
	if _field_label_resolver.is_valid():
		var readable_label: String = str(_field_label_resolver.call(key))
		if not readable_label.is_empty() and readable_label != str(key):
			label = "%s (%s)" % [readable_label, str(key)]
	var readable_value: String = _readable_value_label(value)
	if not readable_value.is_empty():
		label += " — " + readable_value
	return label

func _resolved_item_label(value: Variant, index: int) -> String:
	var label: String = "Item %d" % (index + 1)
	var readable_label: String = _readable_value_label(value)
	if not readable_label.is_empty():
		label += " — " + readable_label
	return label

func _readable_value_label(value: Variant) -> String:
	if not _value_label_resolver.is_valid() or typeof(value) not in [TYPE_STRING, TYPE_STRING_NAME, TYPE_INT]:
		return ""
	return str(_value_label_resolver.call(value))

func _array_items(value: Variant) -> Array:
	var items: Array = []
	for item in value:
		items.append(_duplicate_variant(item))
	return items

func _default_value(value_type: int) -> Variant:
	match value_type:
		TYPE_STRING:
			return ""
		TYPE_INT:
			return 0
		TYPE_FLOAT:
			return 0.0
		TYPE_BOOL:
			return false
		TYPE_ARRAY:
			return []
		TYPE_DICTIONARY:
			return {}
	return null

func _duplicate_variant(value: Variant) -> Variant:
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value
