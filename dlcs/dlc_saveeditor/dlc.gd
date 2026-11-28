extends DLC_Base

const DLC_LOAD_ORDER: int = 999
const DLC_ID: int = 3822897763
const DLC_NAME: String = "dlc_saveeditor"
const DLC_MENU_SCENE_PATH: String = "res://dlcs/dlc_saveeditor/save_editor.tscn"

var log_prefix := "[%s] " % DLC_NAME.trim_prefix("dlc_").to_camel_case()

func MakeLogString(text):
	return log_prefix + text

var ui_scene_instance: Node = null

func get_dlc_name() -> String: return DLC_NAME

func initialize_dlc() -> bool:	
	# This is a pseudo-DLC, not a real Steam DLC, so we skip the Steam check
	print(MakeLogString("Initializing save editor..."))

	if !load_ui_scene():
		return false

	GlobalMenus.add_child(ui_scene_instance)
	print(MakeLogString("Save editor UI added to GlobalMenus"))
	
	return true

func load_ui_scene() -> bool:
	if ui_scene_instance != null:
		printerr(MakeLogString("UI already instantiated"))
		return false
	
	var scene := load(DLC_MENU_SCENE_PATH)
	if scene == null:
		printerr(MakeLogString("Failed to load UI from disk"))
		return false
		
	ui_scene_instance = scene.instantiate()
	if ui_scene_instance == null:
		printerr(MakeLogString("Failed to instantiate UI"))
		return false
	print(MakeLogString("UI successfully instantiated"))
	return true