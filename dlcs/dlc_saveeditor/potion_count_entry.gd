extends TextureRect

@onready var bottle_icon: TextureRect = %Icon
@onready var potion_name: Label = %Name

func configure(display_name: String, icon: Texture2D) -> void:
	potion_name.text = display_name
	bottle_icon.texture = icon
	bottle_icon.visible = icon != null