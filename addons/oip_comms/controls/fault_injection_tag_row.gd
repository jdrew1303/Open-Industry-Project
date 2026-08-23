@tool
class_name _OIPFaultInjectionTagRow
extends HBoxContainer

## One row in the fault-injection dock: a tag name, a Force toggle, a value
## field, and a Clear button. Forced rows are visually highlighted so an
## active force is never invisible in the list -- the whole point of this
## panel existing is to make "what's currently forced" easy to see, since a
## forgotten forced tag is the classic footgun this kind of tooling runs into.

@onready var _name_label: Label = $NameLabel
@onready var _force_check: CheckBox = $ForceCheck
@onready var _value_edit: LineEdit = $ValueEdit
@onready var _clear_button: Button = $ClearButton

var _tag_group_name: String
var _tag_name: String


func setup(tag_group_name: String, tag_name: String) -> void:
	_tag_group_name = tag_group_name
	_tag_name = tag_name
	_name_label.text = tag_name

	if not _force_check.toggled.is_connected(_on_force_toggled):
		_force_check.toggled.connect(_on_force_toggled)
		_value_edit.text_submitted.connect(_on_value_submitted)
		_clear_button.pressed.connect(_on_clear_pressed)

	_refresh_state()


func _refresh_state() -> void:
	if not Engine.has_singleton("OIPComms"):
		return
	var forced: bool = OIPComms.is_tag_forced(_tag_group_name, _tag_name)
	_force_check.set_pressed_no_signal(forced)
	_value_edit.editable = forced
	_clear_button.disabled = not forced
	# A forced row is easy to miss in a long list otherwise -- highlight it.
	modulate = Color(1.0, 0.75, 0.4) if forced else Color.WHITE


func _on_force_toggled(pressed: bool) -> void:
	if not Engine.has_singleton("OIPComms"):
		return
	if pressed:
		OIPComms.force_tag(_tag_group_name, _tag_name, _value_edit.text.to_float())
	else:
		OIPComms.clear_forced_tag(_tag_group_name, _tag_name)
	_refresh_state()


func _on_value_submitted(new_text: String) -> void:
	if not Engine.has_singleton("OIPComms"):
		return
	if OIPComms.is_tag_forced(_tag_group_name, _tag_name):
		OIPComms.force_tag(_tag_group_name, _tag_name, new_text.to_float())


func _on_clear_pressed() -> void:
	if not Engine.has_singleton("OIPComms"):
		return
	OIPComms.clear_forced_tag(_tag_group_name, _tag_name)
	_refresh_state()
