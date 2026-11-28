class_name SectionTab extends Control

## Base class for all save editor category tabs.
## Each tab extends this class and implements load_from_profile() and apply_to_profile().

func get_profile_value(data: Dictionary, field_key: String, fallback: Variant) -> Variant:
	return data.get(field_key, fallback)

func set_profile_value(data: Dictionary, field_key: String, value: Variant) -> void:
	data[field_key] = value

## Called when the profile is loaded. Subclasses should populate their UI from [data].
func load_from_profile(data: Dictionary) -> void:
	pass

## Called when the user presses Save. Subclasses should write their UI state back to [data].
func apply_to_profile(data: Dictionary) -> void:
	pass
