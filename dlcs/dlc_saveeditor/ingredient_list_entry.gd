extends TextureButton

@onready var ingredient_icon: TextureRect = %Icon
@onready var ingredient_name: Label = %Name

const UNCOLLECTED_MODULATE := Color(0.42, 0.42, 0.42, 1.0)

func _ready() -> void:
	toggled.connect(_on_toggled)
	_update_appearance(button_pressed)

func configure(display_name: String, icon: Texture2D, is_found: bool) -> void:
	ingredient_name.text = display_name
	ingredient_icon.texture = icon
	ingredient_icon.visible = icon != null
	set_collected(is_found)

func set_collected(is_collected: bool) -> void:
	set_pressed_no_signal(is_collected)
	_update_appearance(is_collected)

func _on_toggled(is_collected: bool) -> void:
	_update_appearance(is_collected)

func _update_appearance(is_collected: bool) -> void:
	modulate = Color.WHITE if is_collected else UNCOLLECTED_MODULATE