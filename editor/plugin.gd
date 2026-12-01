@tool
extends EditorPlugin
## Native Blueprint documents are owned by the shared document workspace.
var _shell: VBoxContainer
var _editor: Control
var _parent: Node
var _hint: Label
const Graph = preload("res://addons/projectx_blueprint/graph_definition.gd")

func _handles(object: Object) -> bool:
	for workspace in get_tree().get_nodes_in_group("projectx_document_workspace"):
		if workspace.is_internal_inspection(): return false
	for editor in get_tree().get_nodes_in_group("projectx_fsm_editor"):
		if editor._inspecting_internal: return false
	return object is Graph

func _edit(object: Object) -> void:
	if not object is Graph: return
	var workspaces := get_tree().get_nodes_in_group("projectx_document_workspace")
	if workspaces.is_empty(): return
	if workspaces[0].is_internal_inspection(): return
	workspaces[0].open_graph(object, object.resource_path)

func _enter_tree() -> void:
	pass

func _has_main_screen() -> bool: return false
func _get_plugin_name() -> String: return "蓝图"
func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_base_control().get_theme_icon("VisualShader", "EditorIcons")

func _make_visible(value: bool) -> void:
	pass

func _exit_tree() -> void:
	if is_instance_valid(_shell): _shell.queue_free()
