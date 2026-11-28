extends RefCounted

static func synchronize_stash(profile_data: Dictionary, stash_items: Array, potion_resources: Variant = null) -> Array:
	var synchronized_stash: Array = stash_items.duplicate(true)
	var resources: Array = potion_resources if potion_resources is Array else _get_global_potion_resources()
	for potion_resource in resources:
		var profile_field: String = str(_resource_value(potion_resource, "AmountProfileFieldName", ""))
		var item_resource: Variant = _resource_value(potion_resource, "ItemRes", null)
		var item_id: String = str(_resource_value(item_resource, "ItemID", ""))
		if profile_field.is_empty() or item_id.is_empty() or not profile_data.has(profile_field):
			continue

		var potion_count: Variant = profile_data[profile_field]
		if typeof(potion_count) != TYPE_INT and typeof(potion_count) != TYPE_FLOAT:
			continue
		if float(potion_count) > 0.0:
			if not _stash_contains_item(synchronized_stash, item_id):
				synchronized_stash.append(item_id)
		else:
			_remove_stash_item(synchronized_stash, item_id)
	return synchronized_stash

static func _stash_contains_item(stash_items: Array, item_id: String) -> bool:
	for stash_entry in stash_items:
		if (stash_entry is String or stash_entry is StringName) and str(stash_entry) == item_id:
			return true
	return false

static func _remove_stash_item(stash_items: Array, item_id: String) -> void:
	for stash_index in range(stash_items.size() - 1, -1, -1):
		var stash_entry: Variant = stash_items[stash_index]
		if (stash_entry is String or stash_entry is StringName) and str(stash_entry) == item_id:
			stash_items.remove_at(stash_index)

static func _get_global_potion_resources() -> Array:
	var scene_tree: SceneTree = Engine.get_main_loop() as SceneTree
	if scene_tree == null:
		return []
	var global_node: Node = scene_tree.root.get_node_or_null("Global")
	if global_node == null:
		return []
	var potion_pool: Variant = global_node.get("PotionsPool")
	if not potion_pool is Object:
		return []
	var resources: Variant = potion_pool.get("PotionResources")
	return resources if resources is Array else []

static func _resource_value(resource: Variant, property_name: String, fallback: Variant) -> Variant:
	if resource is Object:
		var value: Variant = resource.get(property_name)
		return fallback if value == null else value
	if resource is Dictionary:
		return resource.get(property_name, fallback)
	return fallback