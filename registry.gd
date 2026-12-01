extends RefCounted
## Trusted code registers dedicated handlers. Graphs cannot choose object methods.

const Types = preload("res://addons/projectx_blueprint/types.gd")
var _actions: Dictionary = {}

func register_action(id: StringName, inputs: Dictionary, handler: Callable) -> bool:
	if id.is_empty() or _actions.has(id) or not handler.is_valid(): return false
	for key in inputs:
		if not Types.identifier(key) or not inputs[key] is int or inputs[key] not in Types.SUPPORTED: return false
	_actions[id] = {"inputs": inputs.duplicate(true), "handler": handler}
	return true

func snapshot() -> Dictionary:
	return _actions.duplicate(true)
