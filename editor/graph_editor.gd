@tool
extends VBoxContainer
## Edits are committed through the owning FSM's single undo history.
const Compiler = preload("res://addons/projectx_blueprint/compiler.gd")
const Values = preload("res://addons/projectx_blueprint/editor/blackboard_panel.gd")
const Types = preload("res://addons/projectx_blueprint/types.gd")
const Registry = preload("res://addons/projectx_blueprint/registry.gd")
const KINDS = ["entry", "constant", "read", "write", "variable", "set_variable", "argument", "add", "less", "equal", "branch", "call", "emit"]
const NAMES = ["事件入口", "常量", "读取黑板", "写入黑板", "读取私有变量", "写入私有变量", "事件参数", "加法", "小于", "相等", "条件分支", "业务调用", "发送事件"]
const PORT_LABELS = {"@in": "执行", "out": "继续", "value": "数值", "condition": "条件", "true": "为真", "false": "为假", "success": "成功", "failure": "失败", "message": "内容", "a": "A", "b": "B"}
const UNRESOLVED_TYPE_TEXT := "类型未解析"
## GraphEdit only starts a drag and only emits disconnection_request when the
## source output slot type is non-negative. Unresolved outputs normally use -1,
## but an unresolved output that still owns a drawn edge must remain removable
## with the mouse, so its slot uses a non-negative sentinel outside
## Types.SUPPORTED. The compiler-facing type remains TYPE_NIL.
const UNRESOLVED_LINKED_SLOT_TYPE := 1000

## GraphEdit's connection input layer covers the ports and passes mouse motion
## to the canvas. Draw the hint on that event, before the viewport tooltip timer.
class PortGraphEdit extends GraphEdit:
	const PORT_HINT_OFFSET := Vector2(14, 18)
	var _port_tooltips: Dictionary = {}
	var _port_hint: Label

	func _ready() -> void:
		_port_hint = Label.new()
		_port_hint.name = "PortTypeHint"
		_port_hint.theme_type_variation = &"TooltipLabel"
		_port_hint.add_theme_stylebox_override("normal", get_theme_stylebox("panel", "TooltipPanel"))
		_port_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_port_hint.z_index = 1
		_port_hint.hide()
		add_child(_port_hint)
		gui_input.connect(_update_port_hint)
		mouse_exited.connect(_port_hint.hide)
		visibility_changed.connect(_port_hint.hide)
		scroll_offset_changed.connect(func(_offset: Vector2) -> void: _port_hint.hide())

	func _update_port_hint(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			_port_hint.hide()
		if not event is InputEventMouseMotion: return
		var point: Vector2 = event.position
		var text := port_tooltip_at(point) if event.button_mask == 0 and Rect2(Vector2.ZERO, size).has_point(point) else ""
		if text.is_empty():
			_port_hint.hide()
			return
		if _port_hint.text != text:
			_port_hint.text = text
			_port_hint.reset_size()
		var far_edge := (size - _port_hint.size).max(Vector2.ZERO)
		var offset := PORT_HINT_OFFSET
		if point.x + offset.x > far_edge.x: offset.x = -offset.x - _port_hint.size.x
		if point.y + offset.y > far_edge.y: offset.y = -offset.y - _port_hint.size.y
		_port_hint.position = (point + offset).clamp(Vector2.ZERO, far_edge)
		_port_hint.show()

	func clear_port_tooltips() -> void:
		_port_tooltips.clear()
		_port_hint.hide()

	func set_port_tooltip(node_name: StringName, index: int, output: bool, text: String) -> void:
		var key := String(node_name)
		if not _port_tooltips.has(key):
			_port_tooltips[key] = {"inputs": {}, "outputs": {}}
		_port_tooltips[key]["outputs" if output else "inputs"][index] = text

	func port_tooltip_at(at_position: Vector2) -> String:
		# Match GraphEdit's own hit testing: topmost node first, and stop at the
		# first node under the cursor so hidden ports do not answer.
		for i in range(get_child_count() - 1, -1, -1):
			var node := get_child(i) as GraphNode
			if node == null or not node.is_visible_in_tree(): continue
			var tooltips: Variant = _port_tooltips.get(String(node.name))
			if not tooltips is Dictionary: continue
			var text := _data_port_tooltip(node, tooltips, at_position)
			if not text.is_empty(): return text
			if Rect2(node.position, node.size * node.scale).has_point(at_position): break
		return ""

	func _data_port_tooltip(node: GraphNode, tooltips: Dictionary, at_position: Vector2) -> String:
		for output in [false, true]:
			var indices: Dictionary = tooltips["outputs" if output else "inputs"]
			var count := node.get_output_port_count() if output else node.get_input_port_count()
			for index in indices:
				if index >= count: continue
				var center: Vector2 = node.position + (node.get_output_port_position(index) if output else node.get_input_port_position(index)) * node.scale
				if _in_port_hotzone(node, index, output, at_position, center):
					return indices[index]
		return ""

	func _in_port_hotzone(node: GraphNode, index: int, output: bool, at_position: Vector2, center: Vector2) -> bool:
		# Mirrors GraphEdit::is_in_port_hotzone. Port hotzones are constant in
		# screen space, while the node and its slots are scaled by zoom.
		var port_icon: Texture2D = node.get_theme_icon("port")
		var height := float(port_icon.get_height()) if port_icon != null else 0.0
		var slot := node.get_output_port_slot(index) if output else node.get_input_port_slot(index)
		if slot >= 0 and slot < node.get_child_count():
			var row := node.get_child(slot, false) as Control
			if row != null: height = maxf(height, row.size.y)
		var outer := float(get_theme_constant("port_hotzone_outer_extent"))
		var inner := float(get_theme_constant("port_hotzone_inner_extent"))
		var width := (outer + inner) * node.scale.x
		var left := (inner if output else outer) * node.scale.x
		var hotzone := Rect2(center - Vector2(left, height * node.scale.y * 0.5), Vector2(width, height * node.scale.y))
		return hotzone.has_point(at_position)

class DebugOverlayLayer extends Control:
	var draw_callback: Callable

	func _draw() -> void:
		if draw_callback.is_valid():
			draw_callback.call(self)


enum FieldAction { READ, WRITE }
signal back_requested
signal inspect_requested(resource: Resource)
signal edit_requested(resource: Resource, changes: Dictionary, title: String)
var document: Resource
var schema: Resource
var canvas: PortGraphEdit
var selected_id: String = ""
var _name: LineEdit
var _heading: Label
var _palette: OptionButton
var _key: LineEdit
var _value: LineEdit
var _type: OptionButton
var _status: Label
var _ports: Dictionary = {}
var _back_button: Button
var _node_menu: PopupMenu
var _spawn_position: Vector2 = Vector2.INF
var _menu_position: Vector2
var _field_drop_menu: PopupMenu
var _field_drop_data: Dictionary = {}
var _field_drop_position: Vector2
var _marker_layer: Control
var _markers: Array[Dictionary] = []
var _debug_layer: DebugOverlayLayer
var _debug_trace: Dictionary = {}
var _debug_snapshot_time_msec: int = 0
var _debug_snapshot_local_msec: int = 0
var _debug_paused: bool = false
var _debug_anim_time: float = 0.0
var _rebuild_generation: int = 0

func _ready() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	_back_button = Button.new()
	_back_button.text = "← 返回动作时间轴"
	_back_button.pressed.connect(func() -> void: back_requested.emit())
	toolbar.add_child(_back_button)
	_heading = Label.new()
	toolbar.add_child(_heading)
	_name = LineEdit.new()
	_name.custom_minimum_size.x = 180
	_name.placeholder_text = "蓝图名称"
	_name.text_submitted.connect(_rename)
	_name.focus_exited.connect(func() -> void: _rename(_name.text))
	toolbar.add_child(_name)
	_palette = OptionButton.new()
	for label in NAMES: _palette.add_item(label)
	add_child(_palette)
	_palette.hide()
	canvas = PortGraphEdit.new()
	canvas.custom_minimum_size = Vector2(480, 250)
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.right_disconnects = true
	# GraphEdit gates connection_request by slot type. Advertise the same
	# conversion pairs the compiler accepts so a mouse drag actually reaches the
	# editor callback for conversions such as float -> int.
	for source_type in Types.SUPPORTED:
		for target_type in Types.SUPPORTED:
			if Types.can_convert(source_type, target_type):
				canvas.add_valid_connection_type(source_type, target_type)
	canvas.connection_request.connect(_connect)
	canvas.disconnection_request.connect(_disconnect)
	canvas.delete_nodes_request.connect(_delete_nodes)
	canvas.popup_request.connect(_popup_nodes)
	canvas.set_drag_forwarding(Callable(), _can_drop_blackboard_field, _drop_blackboard_field)
	add_child(canvas)
	_marker_layer = Control.new()
	_marker_layer.name = "ConversionMarkers"
	_marker_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_marker_layer)
	_marker_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_debug_layer = DebugOverlayLayer.new()
	_debug_layer.name = "RuntimeDebugOverlay"
	_debug_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_layer.draw_callback = _draw_runtime_debug
	canvas.add_child(_debug_layer)
	_debug_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_node_menu = PopupMenu.new()
	add_child(_node_menu)
	_node_menu.id_pressed.connect(func(id: int) -> void:
		if id == 100: delete_selected()
		elif id == 101: inspect_requested.emit(document)
		else:
			_palette.select(id)
			_spawn_position = _canvas_to_graph(_menu_position)
			add_node())
	_field_drop_menu = PopupMenu.new()
	add_child(_field_drop_menu)
	_field_drop_menu.add_item("读取黑板", FieldAction.READ)
	_field_drop_menu.add_item("写入黑板", FieldAction.WRITE)
	_field_drop_menu.id_pressed.connect(_add_blackboard_node)
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree(): _cancel_blackboard_drop())
	var config := HBoxContainer.new()
	add_child(config)
	_key = LineEdit.new()
	_key.placeholder_text = "字段名 / 事件名 / 能力标识"
	_key.custom_minimum_size.x = 210
	config.add_child(_key)
	_type = OptionButton.new()
	for label in Values.LABELS: _type.add_item(label)
	config.add_child(_type)
	_value = LineEdit.new()
	_value.placeholder_text = "常量值"
	_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	config.add_child(_value)
	_button(config, "应用节点配置", _apply_config)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)

func _process(delta: float) -> void:
	# GraphEdit owns node and viewport transforms, so marker annotations follow
	# the live controls rather than a snapshot taken while rebuilding.
	if not is_visible_in_tree():
		return
	if not _markers.is_empty():
		_layout_markers()
	if _debug_trace is Dictionary and not _debug_trace.is_empty() and is_instance_valid(_debug_layer):
		if not _debug_paused:
			_debug_anim_time = (_debug_anim_time if _debug_anim_time is float else 0.0) + delta
		_debug_layer.queue_redraw()


func set_runtime_trace(trace: Dictionary, snapshot_time_msec: int, paused: bool = false) -> void:
	if trace.is_empty():
		clear_runtime_trace()
		return
	_debug_trace = trace.duplicate(true)
	_debug_snapshot_time_msec = snapshot_time_msec
	_debug_snapshot_local_msec = Time.get_ticks_msec()
	_debug_paused = paused
	if is_instance_valid(_debug_layer):
		_debug_layer.queue_redraw()


func clear_runtime_trace() -> void:
	if _debug_trace.is_empty(): return
	_debug_trace.clear()
	if is_instance_valid(_debug_layer):
		_debug_layer.queue_redraw()

func _button(parent: Node, text: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(callback)
	parent.add_child(button)

func set_graph(graph: Resource, board: Resource, context: String = "") -> void:
	if document != graph or schema != board:
		_cancel_blackboard_drop()
	if document != graph:
		selected_id = ""
		if _key != null:
			_key.text = ""
			_value.text = ""
			_key.editable = false
			_value.editable = false
			_type.disabled = true
	document = graph
	schema = board
	if canvas == null: return
	_heading.text = context
	_name.text = graph.display_name
	_rebuild()

func _rename(value: String) -> void:
	value = value.strip_edges()
	if document != null and not value.is_empty() and value != document.display_name:
		edit_requested.emit(document, {"display_name": value}, "重命名蓝图")

func set_back_label(text: String) -> void:
	_back_button.text = text

func _node(id: String) -> Dictionary:
	if document == null: return {}
	for node in document.nodes:
		if String(node.id) == id: return node
	return {}

func _input_names(node: Dictionary) -> Array:
	match String(node.type):
		"write", "set_variable": return ["value"]
		"branch": return ["condition"]
		"add", "less", "equal": return ["a", "b"]
		"call": return ["message"] if node.get("config", {}).get("action") == "notify" else []
		"emit":
			var signature: Variant = document.events.get(node.get("config", {}).get("event"), {})
			return signature.keys() if signature is Dictionary else []
	return []

func _editor_actions() -> Dictionary:
	# Keep port resolution aligned with the compiler context used by validation.
	var registry := Registry.new()
	registry.register_action(&"notify", {"message": TYPE_STRING}, func(_a: Dictionary, _b: Dictionary) -> bool: return true)
	return registry.snapshot()

func _editor_events() -> Dictionary:
	var events: Dictionary = Compiler.RESERVED.duplicate(true)
	if document.events is Dictionary:
		for name in document.events:
			if document.events[name] is Dictionary:
				events[name] = document.events[name].duplicate(true)
	return events

## resolved_types supplies the compiler's declaration-driven ports first; static
## and stored ports remain visible with an unresolved type when context is gone.
func _display_inputs(node: Dictionary, resolved_types: Dictionary) -> Array:
	var names: Array = []
	for key in resolved_types.keys():
		names.append(key)
	for key in _input_names(node):
		if not names.has(key): names.append(key)
	for key in node.get("inputs", {}).keys():
		if not names.has(key): names.append(key)
	return names

func _port_tooltip(type: int) -> String:
	if type in Types.SUPPORTED: return "类型：" + Types.type_name(type)
	return UNRESOLVED_TYPE_TEXT

func _rebuild() -> void:
	_rebuild_generation += 1
	var generation := _rebuild_generation
	_clear_markers()
	canvas.clear_port_tooltips()
	canvas.clear_connections()
	for child in canvas.get_children():
		if child is GraphNode:
			canvas.remove_child(child)
			child.queue_free()
	_ports.clear()
	var fields: Dictionary = schema.fields if schema != null else {}
	var variables: Dictionary = document.variables if document.variables is Dictionary else {}
	var actions := _editor_actions()
	var events := _editor_events()
	var compiler := Compiler.new()
	# A source whose field/context was removed may still be referenced by an
	# existing target input. Keep those edges removable even though the port
	# type itself no longer resolves.
	var linked_sources := {}
	for node in document.nodes:
		for target in node.get("inputs", {}).values():
			linked_sources[String(target)] = true
	for index in range(document.nodes.size()):
		var source: Dictionary = document.nodes[index]
		var node := GraphNode.new()
		node.name = "N%s" % index
		var kind_index := KINDS.find(source.type)
		var config: Dictionary = source.get("config", {})
		var summary := str(config.get("key", config.get("event", config.get("action", config.get("value", "")))))
		node.title = (NAMES[kind_index] if kind_index >= 0 else "未知节点") + (" · " + summary if not summary.is_empty() else "")
		node.tooltip_text = "节点标识：" + String(source.id)
		node.position_offset = source.get("position", Vector2(60 + index * 190, 80 + (index % 3) * 100))
		node.selected = String(source.id) == selected_id
		var pure: bool = source.type in Compiler.PURE
		var output_types: Dictionary = {}
		if pure:
			output_types["value"] = compiler.resolve_output_type(source, fields, variables)
		var resolved_inputs := compiler.resolve_input_types(source, fields, variables, actions, events)
		var inputs: Array = []
		var outputs: Array = []
		var rows: Array = []
		if pure:
			outputs.append("value")
			rows.append({"left": "", "right": "value", "data": true})
		else:
			var exits: Array = ["true", "false"] if source.type == "branch" else ["success", "failure"] if source.type == "call" else ["out"]
			if source.type != "entry": inputs.append("@in")
			for i in range(exits.size()):
				rows.append({"left": "@in" if i == 0 and source.type != "entry" else "", "right": exits[i], "data": false})
				outputs.append(exits[i])
		var input_types: Dictionary = {}
		var input_keys := _display_inputs(source, resolved_inputs)
		for key in input_keys:
			input_types[key] = resolved_inputs.get(key, TYPE_NIL)
			inputs.append(key)
			rows.append({"left": key, "right": "", "data": true})
		for i in range(rows.size()):
			var row: Dictionary = rows[i]
			var label := Label.new()
			label.text = "%s     %s" % [PORT_LABELS.get(row.left, row.left), PORT_LABELS.get(row.right, row.right)]
			label.custom_minimum_size.x = 140
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			node.add_child(label)
			var color := Color("69cee8") if row.data else Color("f4c36e")
			var left_type := 0
			var right_type := 0
			if row.data:
				if not row.left.is_empty():
					var input_type: int = input_types.get(row.left, TYPE_NIL)
					left_type = input_type if input_type in Types.SUPPORTED else -1
				if not row.right.is_empty():
					var output_type: int = output_types.get(row.right, TYPE_NIL)
					if output_type in Types.SUPPORTED:
						right_type = output_type
					elif linked_sources.has(String(source.id)):
						right_type = UNRESOLVED_LINKED_SLOT_TYPE
					else:
						right_type = -1
			node.set_slot(i, not row.left.is_empty(), left_type, color, not row.right.is_empty(), right_type, color)
		for key in input_keys:
			canvas.set_port_tooltip(node.name, inputs.find(key), false, _port_tooltip(input_types.get(key, TYPE_NIL)))
		if pure:
			canvas.set_port_tooltip(node.name, 0, true, _port_tooltip(output_types.get("value", TYPE_NIL)))
		canvas.add_child(node)
		preload("res://addons/projectx_fsm/editor/node_style.gd").apply(node, "event" if source.type == "entry" else "control" if source.type == "branch" else "data" if pure else "business")
		_ports[node.name] = {"id": String(source.id), "inputs": inputs, "outputs": outputs,
			"input_types": input_types, "output_types": output_types}
		node.node_selected.connect(_select.bind(String(source.id)))
		node.dragged.connect(func(_from: Vector2, to: Vector2) -> void: _move(String(source.id), to))
	# GraphEdit cannot draw a connection while its GraphNodes are hidden: their
	# port caches are empty, and the deferred connection draw reads the source
	# ports. Defer the hand-off until the canvas is visible so every connected
	# port index is valid before GraphEdit owns the connection.
	_connect_edges.call_deferred(generation)
	if _marker_layer != null:
		canvas.move_child(_marker_layer, canvas.get_child_count() - 1)
	if is_instance_valid(_debug_layer):
		canvas.move_child(_debug_layer, canvas.get_child_count() - 1)
		_debug_layer.queue_redraw()
	_rebuild_markers()
	_status.text = "右键空白处创建节点；Delete 删除所选节点。Ctrl+S 保存，Ctrl+Shift+K 校验。"
	if not selected_id.is_empty() and not _node(selected_id).is_empty(): _select(selected_id)

func _connect_edges(generation: int) -> void:
	if generation != _rebuild_generation or not is_inside_tree() or not is_instance_valid(canvas): return
	while not canvas.is_visible_in_tree():
		await get_tree().process_frame
		if generation != _rebuild_generation or not is_inside_tree() or not is_instance_valid(canvas): return
	for node_name in _ports:
		var ports: Dictionary = _ports[node_name]
		var source := _node(ports.id)
		var from_node := canvas.get_node_or_null(NodePath(String(node_name))) as GraphNode
		if from_node == null: continue
		for port in source.get("next", {}):
			var target_name := _visual_name(String(source.next[port]))
			if target_name == &"" or not ports.outputs.has(port): continue
			var to_node := canvas.get_node_or_null(NodePath(String(target_name))) as GraphNode
			if to_node == null: continue
			var from_port: int = ports.outputs.find(port)
			if from_port < 0 or from_port >= from_node.get_output_port_count() or to_node.get_input_port_count() < 1: continue
			canvas.connect_node(node_name, from_port, target_name, 0)
		for port in source.get("inputs", {}):
			var from_name := _visual_name(String(source.inputs[port]))
			if from_name == &"" or not ports.inputs.has(port): continue
			var from_ports: Dictionary = _ports[from_name]
			if not from_ports.outputs.has("value"): continue
			var source_node := canvas.get_node_or_null(NodePath(String(from_name))) as GraphNode
			var target_node := canvas.get_node_or_null(NodePath(String(node_name))) as GraphNode
			if source_node == null or target_node == null: continue
			var data_from: int = from_ports.outputs.find("value")
			var data_to: int = ports.inputs.find(port)
			if data_from < 0 or data_to < 0: continue
			if data_from >= source_node.get_output_port_count() or data_to >= target_node.get_input_port_count(): continue
			canvas.connect_node(from_name, data_from, node_name, data_to)

func _clear_markers() -> void:
	_markers.clear()
	if _marker_layer == null: return
	for child in _marker_layer.get_children():
		_marker_layer.remove_child(child)
		child.free()

func _rebuild_markers() -> void:
	_clear_markers()
	if _marker_layer == null: return
	for node_name in _ports:
		var target_ports: Dictionary = _ports[node_name]
		var target := _node(target_ports.id)
		for port in target.get("inputs", {}):
			var target_index: int = target_ports.inputs.find(port)
			if target_index < 0: continue
			var from_name := _visual_name(String(target.inputs[port]))
			if from_name == &"": continue
			var from_ports: Dictionary = _ports[from_name]
			if not from_ports.outputs.has("value"): continue
			var from_type: int = from_ports.output_types.get("value", TYPE_NIL)
			var to_type: int = target_ports.input_types.get(port, TYPE_NIL)
			if from_type == to_type or from_type == TYPE_NIL or to_type == TYPE_NIL: continue
			if not Types.can_convert(from_type, to_type): continue
			var label := Label.new()
			label.name = "Conversion_%s_%s" % [node_name, port]
			label.text = Types.conversion_label(from_type, to_type)
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			label.add_theme_font_size_override("font_size", 11)
			label.add_theme_color_override("font_color", Color("f4d79e"))
			var style := StyleBoxFlat.new()
			style.bg_color = Color(0.06, 0.07, 0.09, 0.92)
			style.border_color = Color("e8b96a")
			style.set_border_width_all(1)
			style.set_corner_radius_all(4)
			style.content_margin_left = 6
			style.content_margin_right = 6
			style.content_margin_top = 1
			style.content_margin_bottom = 1
			label.add_theme_stylebox_override("normal", style)
			_marker_layer.add_child(label)
			label.reset_size()
			_markers.append({"label": label,
				"from": from_name, "from_port": from_ports.outputs.find("value"),
				"to": node_name, "to_port": target_index})
	_layout_markers()

func _layout_markers() -> void:
	for marker in _markers:
		var label: Label = marker.get("label")
		if not is_instance_valid(label): continue
		var from_node := canvas.get_node_or_null(String(marker.from)) as GraphNode
		var to_node := canvas.get_node_or_null(String(marker.to)) as GraphNode
		if from_node == null or to_node == null: continue
		# GraphNode builds its port caches during the first layout pass; skip a
		# frame rather than querying an out-of-range port on a fresh node.
		if marker.from_port >= from_node.get_output_port_count() or marker.to_port >= to_node.get_input_port_count(): continue
		var start: Vector2 = from_node.position + from_node.get_output_port_position(marker.from_port) * from_node.scale
		var end: Vector2 = to_node.position + to_node.get_input_port_position(marker.to_port) * to_node.scale
		label.position = ((start + end) * 0.5 - label.size * 0.5 + Vector2(0, -14)).round()

## Resolved editor-facing port type. TYPE_NIL means the current document
## context cannot type the port (for example a missing field or signature).
func resolved_port_type(node_id: String, port: String, output: bool = false) -> int:
	for node_name in _ports:
		if _ports[node_name].id != node_id: continue
		var types: Dictionary = _ports[node_name].get("output_types" if output else "input_types", {})
		return types.get(port, TYPE_NIL)
	return TYPE_NIL

func port_index(node_id: String, port: String, output: bool = false) -> int:
	for node_name in _ports:
		if _ports[node_name].id != node_id: continue
		return _ports[node_name].get("outputs" if output else "inputs", []).find(port)
	return -1

func conversion_labels() -> PackedStringArray:
	var result := PackedStringArray()
	for marker in _markers:
		var label: Label = marker.get("label")
		if is_instance_valid(label): result.append(label.text)
	return result

func _visual_name(id: String) -> StringName:
	for key in _ports:
		if _ports[key].id == id: return key
	return &""

func _select(id: String) -> void:
	selected_id = id
	var node := _node(id)
	var config: Dictionary = node.get("config", {})
	_key.text = str(config.get("key", config.get("event", config.get("action", ""))))
	_type.select(maxi(0, Types.SUPPORTED.find(config.get("value_type", typeof(config.get("value", 0))))))
	_value.text = Values.value_text(config.get("value", 0))
	_key.editable = node.get("type") in ["entry", "read", "write", "variable", "set_variable", "argument", "call", "emit"]
	_value.editable = node.get("type") == "constant"
	_type.disabled = node.get("type") not in ["constant", "argument", "add", "less", "equal"]

func _commit(nodes: Array, title: String) -> void:
	edit_requested.emit(document, {"nodes": nodes}, title)

func _move(id: String, position: Vector2) -> void:
	var nodes: Array = document.nodes.duplicate(true)
	for node in nodes:
		if String(node.id) == id: node.position = position
	_commit(nodes, "移动蓝图节点")

func add_node() -> void:
	if document == null: return
	var kind: String = KINDS[_palette.selected]
	var config := {}
	match kind:
		"entry", "emit": config.event = "enter" if kind == "entry" else "event"
		"constant": config.value = 0
		"read", "write", "variable", "set_variable": config.key = "field"
		"argument": config = {"key": "delta", "value_type": TYPE_FLOAT}
		"add", "less", "equal": config.value_type = TYPE_INT
		"call": config.action = "notify"
	var offset := maxi(0, document.nodes.size() - 2)
	var position := _spawn_position if _spawn_position.is_finite() else canvas.scroll_offset + Vector2(360 + (offset % 3) * 280, 100 + (offset / 3) * 190)
	_spawn_position = Vector2.INF
	_append_node(kind, config, position)

func _append_node(kind: String, config: Dictionary, position: Vector2) -> void:
	var nodes: Array = document.nodes.duplicate(true)
	var id := "node_" + Resource.generate_scene_unique_id()
	nodes.append({"id": id, "type": kind, "config": config, "position": position})
	selected_id = id
	_commit(nodes, "新增蓝图节点")

func _apply_config() -> void:
	if selected_id.is_empty(): return
	var nodes: Array = document.nodes.duplicate(true)
	for node in nodes:
		if String(node.id) != selected_id: continue
		var config: Dictionary = node.get("config", {}).duplicate(true)
		var type: int = Types.SUPPORTED[_type.selected]
		match String(node.type):
			"constant":
				var value := Values.parse_value(_value.text, type)
				if value.is_empty():
					_status.text = "常量值与类型不匹配"
					return
				config.value = value.value
			"entry", "emit": config.event = _key.text.strip_edges()
			"read", "write", "variable", "set_variable", "argument": config.key = _key.text.strip_edges()
			"call": config.action = _key.text.strip_edges()
		if node.type in ["argument", "add", "less", "equal"]: config.value_type = type
		node.config = config
	_commit(nodes, "编辑蓝图节点配置")

func _connect(from: StringName, from_port: int, to: StringName, to_port: int) -> void:
	var a: Dictionary = _ports[from]
	var b: Dictionary = _ports[to]
	var output: String = a.outputs[from_port]
	var input: String = b.inputs[to_port]
	var data := output == "value"
	if data == (input == "@in"): return
	if data:
		var source_type: int = a.output_types.get(output, TYPE_NIL)
		var target_type: int = b.input_types.get(input, TYPE_NIL)
		if source_type == TYPE_NIL or target_type == TYPE_NIL:
			_status.text = "无法连接：%s → %s 的类型未解析" % [a.id, b.id]
			return
		if not Types.can_convert(source_type, target_type):
			_status.text = "不兼容的数据类型：%s" % Types.conversion_label(source_type, target_type)
			return
	var nodes: Array = document.nodes.duplicate(true)
	for node in nodes:
		if String(node.id) == (b.id if data else a.id):
			var map: Dictionary = node.get("inputs" if data else "next", {}).duplicate()
			map[input if data else output] = a.id if data else b.id
			node["inputs" if data else "next"] = map
	_commit(nodes, "连接蓝图节点")

func _disconnect(from: StringName, from_port: int, to: StringName, to_port: int) -> void:
	var a: Dictionary = _ports[from]
	var b: Dictionary = _ports[to]
	var data: bool = a.outputs[from_port] == "value"
	var nodes: Array = document.nodes.duplicate(true)
	for node in nodes:
		if String(node.id) == (b.id if data else a.id):
			var map: Dictionary = node.get("inputs" if data else "next", {}).duplicate()
			map.erase(b.inputs[to_port] if data else a.outputs[from_port])
			node["inputs" if data else "next"] = map
	_commit(nodes, "断开蓝图连线")

func delete_selected() -> void:
	var selected: Array[StringName] = []
	for child in canvas.get_children():
		if child is GraphNode and child.selected: selected.append(child.name)
	_delete_nodes(selected)

func _delete_nodes(names: Array[StringName]) -> void:
	var ids: Array = names.map(func(name: StringName) -> String: return _ports[name].id)
	if ids.is_empty(): return
	var nodes: Array[Dictionary] = []
	for original in document.nodes:
		if String(original.id) in ids: continue
		var node: Dictionary = original.duplicate(true)
		for field in ["inputs", "next"]:
			var links: Dictionary = node.get(field, {})
			for key in links.keys():
				if String(links[key]) in ids: links.erase(key)
		nodes.append(node)
	selected_id = ""
	_commit(nodes, "删除蓝图节点及连线")

func validate_graph() -> PackedStringArray:
	var registry := Registry.new()
	registry.register_action(&"notify", {"message": TYPE_STRING}, func(_a: Dictionary, _b: Dictionary) -> bool: return true)
	var compiler := Compiler.new()
	compiler.compile(document, schema.fields if schema != null else {}, registry.snapshot())
	_status.text = "蓝图校验通过" if compiler.errors.is_empty() else "\n".join(compiler.errors)
	return compiler.errors

func _popup_nodes(position: Vector2) -> void:
	_menu_position = position
	_node_menu.clear()
	var over_node := false
	for child in canvas.get_children():
		if child is GraphNode and Rect2(child.position, child.size * child.scale).has_point(position):
			child.selected = true
			over_node = true
	if over_node: _node_menu.add_item("删除所选节点", 100)
	else:
		for i in range(NAMES.size()): _node_menu.add_item(NAMES[i], i)
	_node_menu.add_separator()
	_node_menu.add_item("图变量与事件配置", 101)
	_node_menu.position = Vector2i(canvas.get_screen_transform() * position)
	_node_menu.popup()

func _canvas_to_graph(position: Vector2) -> Vector2:
	return (canvas.scroll_offset + position) / canvas.zoom

func _blackboard_field(data: Variant) -> Dictionary:
	if document == null or schema == null or not data is Dictionary:
		return {}
	if data.get("kind") != Types.FIELD_DRAG_KIND or data.get("schema") != schema:
		return {}
	var key: Variant = data.get("key")
	if not Types.identifier(key): return {}
	var field: Variant = schema.fields.get(key)
	if not field is Dictionary or field.get("type") not in Types.SUPPORTED: return {}
	return field

func _can_drop_blackboard_field(position: Vector2, data: Variant) -> bool:
	return Rect2(Vector2.ZERO, canvas.size).has_point(position) and not _blackboard_field(data).is_empty()

func _drop_blackboard_field(position: Vector2, data: Variant) -> void:
	if not _can_drop_blackboard_field(position, data): return
	var field := _blackboard_field(data)
	var writable: bool = field.get("writable", true) == true
	_field_drop_data = data.duplicate()
	_field_drop_position = _canvas_to_graph(position)
	_field_drop_menu.set_item_disabled(FieldAction.WRITE, not writable)
	_field_drop_menu.set_item_tooltip(FieldAction.WRITE, "变量已锁定，蓝图只能读取" if not writable else "")
	_node_menu.hide()
	_field_drop_menu.position = Vector2i(canvas.get_screen_transform() * position)
	_field_drop_menu.popup()

func _cancel_blackboard_drop() -> void:
	_field_drop_data.clear()
	if _field_drop_menu != null: _field_drop_menu.hide()

func _add_blackboard_node(action: int) -> void:
	var field := _blackboard_field(_field_drop_data)
	var key: Variant = _field_drop_data.get("key")
	_field_drop_data.clear()
	if field.is_empty(): return
	match action:
		FieldAction.READ:
			_append_node("read", {"key": key}, _field_drop_position)
		FieldAction.WRITE:
			if field.get("writable", true) == true:
				_append_node("write", {"key": key}, _field_drop_position)


func _trace_recency(item_time_msec: int) -> float:
	if item_time_msec <= 0 or _debug_snapshot_time_msec <= 0:
		return 0.0
	var local_dt := 0.0 if _debug_paused else float(maxi(0, Time.get_ticks_msec() - _debug_snapshot_local_msec)) / 1000.0
	var age := float(maxi(0, _debug_snapshot_time_msec - item_time_msec)) / 1000.0 + local_dt
	return clampf(1.0 - age / 1.6, 0.0, 1.0)


func _connection_curve(start: Vector2, end: Vector2) -> PackedVector2Array:
	if is_instance_valid(canvas):
		var pts := canvas.get_connection_line(start, end)
		if pts.size() >= 2:
			return pts
	var dx := maxf(48.0 * clampf(canvas.zoom, 0.5, 1.5), absf(end.x - start.x) * 0.45)
	var cp1 := start + Vector2(dx, 0.0)
	var cp2 := end - Vector2(dx, 0.0)
	var out := PackedVector2Array()
	var steps := 24
	out.resize(steps + 1)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var u := 1.0 - t
		out[i] = u * u * u * start + 3.0 * u * u * t * cp1 + 3.0 * u * t * t * cp2 + t * t * t * end
	return out


func _sample_curve(points: PackedVector2Array, t: float) -> Vector2:
	if points.is_empty(): return Vector2.ZERO
	if points.size() == 1: return points[0]
	var total := 0.0
	for i in range(points.size() - 1):
		total += points[i].distance_to(points[i + 1])
	if total <= 0.001: return points[0]
	var target := clampf(t, 0.0, 1.0) * total
	var acc := 0.0
	for i in range(points.size() - 1):
		var seg := points[i].distance_to(points[i + 1])
		if acc + seg >= target and seg > 0.0001:
			return points[i].lerp(points[i + 1], (target - acc) / seg)
		acc += seg
	return points[points.size() - 1]


func _has_conversion_marker(from_name: StringName, from_port: int, to_name: StringName, to_port: int) -> bool:
	for marker in _markers:
		if marker.get("from") == from_name and int(marker.get("from_port", -1)) == from_port and marker.get("to") == to_name and int(marker.get("to_port", -1)) == to_port:
			return true
	return false


func _draw_rounded_border(layer: Control, rect: Rect2, radius: float, color: Color, width: float) -> void:
	var r := minf(radius, minf(rect.size.x, rect.size.y) * 0.45)
	var pts := PackedVector2Array()
	var corners := [
		[Vector2(rect.end.x - r, rect.position.y + r), -PI * 0.5, 0.0],
		[Vector2(rect.end.x - r, rect.end.y - r), 0.0, PI * 0.5],
		[Vector2(rect.position.x + r, rect.end.y - r), PI * 0.5, PI],
		[Vector2(rect.position.x + r, rect.position.y + r), PI, PI * 1.5],
	]
	for corner in corners:
		var center: Vector2 = corner[0]
		var a0: float = corner[1]
		var a1: float = corner[2]
		for step in range(7):
			var angle := lerpf(a0, a1, float(step) / 6.0)
			pts.append(center + Vector2(cos(angle), sin(angle)) * r)
	if not pts.is_empty():
		pts.append(pts[0])
		layer.draw_polyline(pts, color, width, true)


func _draw_runtime_debug(layer: Control) -> void:
	if _debug_trace.is_empty() or not is_instance_valid(canvas):
		return
	var font := get_theme_default_font()
	if font == null: font = ThemeDB.fallback_font
	var s := clampf(canvas.zoom, 0.55, 1.5)
	var latest_seq := int(_debug_trace.get("exec_seq", -1))
	var last_node_id := String(_debug_trace.get("last_node_id", ""))
	var ci := layer.get_canvas_item()

	# 1. Execution flow wires (golden-orange animated stream following execution order)
	var flow_edges: Dictionary = _debug_trace.get("flow_edges", {})
	for edge_key in flow_edges:
		var edge: Dictionary = flow_edges[edge_key]
		var from_name := _visual_name(String(edge.get("from", "")))
		var to_name := _visual_name(String(edge.get("to", "")))
		if from_name == &"" or to_name == &"": continue
		var from_node := canvas.get_node_or_null(NodePath(String(from_name))) as GraphNode
		var to_node := canvas.get_node_or_null(NodePath(String(to_name))) as GraphNode
		if from_node == null or to_node == null: continue
		var from_port: int = _ports[from_name].outputs.find(String(edge.get("from_port", "out")))
		var to_port := 0
		if from_port < 0 or from_port >= from_node.get_output_port_count() or to_port >= to_node.get_input_port_count():
			continue
		var start: Vector2 = from_node.position + from_node.get_output_port_position(from_port) * from_node.scale
		var end: Vector2 = to_node.position + to_node.get_input_port_position(to_port) * to_node.scale
		var pts := _connection_curve(start, end)
		if pts.size() < 2: continue
		var hot := _trace_recency(int(edge.get("time_msec", 0)))
		var is_latest := int(edge.get("seq", -2)) == latest_seq
		var intensity := lerpf(0.55 if is_latest else 0.25, 1.0, hot)
		var wire_col := Color("ffbe4f")
		wire_col.a = intensity
		var glow_col := Color(1.0, 0.72, 0.28, 0.34 * intensity)
		layer.draw_polyline(pts, glow_col, 7.6 * s, true)
		layer.draw_polyline(pts, wire_col, 3.0 * s, true)
		var order_offset := float(int(edge.get("order", 0))) * 0.20
		var pulse_count := 2
		for p in range(pulse_count):
			var t := fposmod(_debug_anim_time * 1.15 - order_offset + float(p) / float(pulse_count), 1.0)
			var pt := _sample_curve(pts, t)
			layer.draw_circle(pt, 5.8 * s, Color(1.0, 0.80, 0.36, 0.35 * intensity))
			layer.draw_circle(pt, 3.0 * s, Color(1.0, 0.94, 0.76, intensity))

	# 2. Data wires + live transferred values displayed directly on the wire
	var data_edges: Dictionary = _debug_trace.get("data_edges", {})
	var value_pills: Array[Dictionary] = []
	for edge_key in data_edges:
		var edge: Dictionary = data_edges[edge_key]
		var from_name := _visual_name(String(edge.get("from", "")))
		var to_name := _visual_name(String(edge.get("to", "")))
		if from_name == &"" or to_name == &"": continue
		var from_node := canvas.get_node_or_null(NodePath(String(from_name))) as GraphNode
		var to_node := canvas.get_node_or_null(NodePath(String(to_name))) as GraphNode
		if from_node == null or to_node == null: continue
		var from_port: int = _ports[from_name].outputs.find("value")
		var to_port: int = _ports[to_name].inputs.find(String(edge.get("to_port", "")))
		if from_port < 0 or to_port < 0 or from_port >= from_node.get_output_port_count() or to_port >= to_node.get_input_port_count():
			continue
		var start: Vector2 = from_node.position + from_node.get_output_port_position(from_port) * from_node.scale
		var end: Vector2 = to_node.position + to_node.get_input_port_position(to_port) * to_node.scale
		var pts := _connection_curve(start, end)
		if pts.size() < 2: continue
		var hot := _trace_recency(int(edge.get("time_msec", 0)))
		var is_latest := int(edge.get("seq", -2)) == latest_seq
		var intensity := lerpf(0.50 if is_latest else 0.28, 1.0, hot)
		var data_col := Color("54e0ff")
		data_col.a = intensity
		layer.draw_polyline(pts, Color(0.32, 0.88, 1.0, 0.26 * intensity), 6.2 * s, true)
		layer.draw_polyline(pts, data_col, 2.4 * s, true)
		var dt := fposmod(_debug_anim_time * 1.05 - float(int(edge.get("order", 0))) * 0.16, 1.0)
		var dpt := _sample_curve(pts, dt)
		layer.draw_circle(dpt, 4.4 * s, Color(0.32, 0.88, 1.0, 0.30 * intensity))
		layer.draw_circle(dpt, 2.3 * s, Color(0.84, 0.98, 1.0, intensity))
		var val_text := String(edge.get("value", ""))
		if not val_text.is_empty():
			var mid := _sample_curve(pts, 0.5)
			if _has_conversion_marker(from_name, from_port, to_name, to_port):
				mid.y += 15.0 * s
			value_pills.append({"pos": mid, "text": val_text, "intensity": intensity, "hot": hot})

	# 3. Node execution highlights (current/latest node + traversed flow/data nodes)
	var nodes_trace: Dictionary = _debug_trace.get("nodes", {})
	var pulse := 0.5 + 0.5 * sin(_debug_anim_time * 5.0)
	for node_id in nodes_trace:
		var info: Dictionary = nodes_trace[node_id]
		var node_name := _visual_name(String(node_id))
		if node_name == &"": continue
		var gn := canvas.get_node_or_null(NodePath(String(node_name))) as GraphNode
		if gn == null or not gn.is_visible_in_tree(): continue
		var rect := Rect2(gn.position, gn.size * gn.scale)
		var is_current := String(node_id) == last_node_id
		var has_error := not String(info.get("error", "")).is_empty()
		var is_data_node := not String(info.get("value", "")).is_empty()
		var hot := _trace_recency(int(info.get("time_msec", 0)))
		var is_latest := int(info.get("seq", -2)) == latest_seq
		var intensity := 1.0 if (is_current or has_error) else lerpf(0.45 if is_latest else 0.20, 1.0, hot)
		var accent := Color("ff6b6b") if has_error else (Color("3ef0a8") if is_current else (Color("54e0ff") if is_data_node else Color("ffbe4f")))
		accent.a = intensity
		var radius := 12.0 * s
		if is_current or has_error or hot > 0.15:
			var glow_box := StyleBoxFlat.new()
			var glow_alpha := lerpf(0.10, 0.24, pulse) if is_current else (0.14 * intensity)
			glow_box.bg_color = Color(accent.r, accent.g, accent.b, glow_alpha)
			glow_box.set_corner_radius_all(roundi(radius + 3.5 * s))
			glow_box.draw(ci, rect.grow(4.5 * s))
		_draw_rounded_border(layer, rect.grow(1.5 * s), radius + 1.5 * s, accent, maxf(2.0, (2.8 if is_current else 2.2) * s))
		if is_current or has_error:
			var tag_text := "✕ 异常" if has_error else ("● 当前节点" if bool(_debug_trace.get("active", true)) else "● 最近执行")
			var tag_font_sz := maxi(9, roundi(11.0 * s))
			var tag_ts := font.get_string_size(tag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_font_sz)
			var pad := Vector2(6.5 * s, 2.0 * s)
			var tag_size := Vector2(tag_ts.x + pad.x * 2.0, maxf(tag_ts.y, font.get_height(tag_font_sz)) + pad.y * 2.0)
			var tag_rect := Rect2(Vector2(rect.end.x - tag_size.x - 4.0 * s, rect.position.y - tag_size.y * 0.65), tag_size)
			var tag_box := StyleBoxFlat.new()
			tag_box.bg_color = Color(0.22, 0.08, 0.09, 0.96) if has_error else Color(0.08, 0.15, 0.14, 0.96)
			tag_box.border_color = accent
			tag_box.set_border_width_all(1)
			tag_box.set_corner_radius_all(maxi(4, roundi(6.0 * s)))
			tag_box.draw(ci, tag_rect)
			layer.draw_string(font, Vector2(tag_rect.position.x + pad.x, tag_rect.position.y + (tag_size.y - font.get_height(tag_font_sz)) * 0.5 + font.get_ascent(tag_font_sz)), tag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_font_sz, accent.lightened(0.25))

	# 4. Draw transferred value pills on top of wires & nodes so values are always legible
	var val_font_sz := maxi(9, roundi(11.5 * s))
	for pill in value_pills:
		var text: String = pill.text
		var intensity: float = pill.intensity
		var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, val_font_sz)
		var pad := Vector2(7.0 * s, 2.5 * s)
		var box_size := Vector2(ts.x + pad.x * 2.0, maxf(ts.y, font.get_height(val_font_sz)) + pad.y * 2.0)
		var center: Vector2 = pill.pos
		var rect := Rect2(center - box_size * 0.5, box_size)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.06, 0.11, 0.15, 0.94 * clampf(intensity + 0.25, 0.65, 1.0))
		style.border_color = Color(0.33, 0.88, 1.0, clampf(intensity, 0.45, 1.0))
		style.set_border_width_all(1)
		style.set_corner_radius_all(maxi(4, roundi(6.0 * s)))
		style.draw(ci, rect)
		var text_col := Color("e8fbff")
		text_col.a = clampf(intensity + 0.25, 0.75, 1.0)
		layer.draw_string(font, Vector2(rect.position.x + pad.x, rect.position.y + (box_size.y - font.get_height(val_font_sz)) * 0.5 + font.get_ascent(val_font_sz)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, val_font_sz, text_col)

