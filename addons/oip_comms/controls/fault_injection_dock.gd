@tool
class_name _OIPFaultInjectionDock
extends Control

## Fault injection dock: force any registered tag, on any protocol, to a
## fixed value for training/troubleshooting scenarios -- e.g. force a sensor
## stuck so a trainee has to diagnose it without touching real hardware.
## Mirrors OIPComms.force_tag()/clear_forced_tag()/clear_all_forced_tags();
## see README.md ("Fault injection") in oip-comms for the full semantics.
##
## Deliberately a *separate* dock panel from the existing "Comms" dock
## (oip_comms_dock.gd) rather than a new tab bolted onto it -- that dock's
## layout is flat (not a TabContainer) and already carries real, working
## tag-group config UI; adding this alongside it is zero-risk to that,
## whereas restructuring it into tabs would touch working code for no
## functional gain.

const TAG_ROW := preload("res://addons/oip_comms/controls/fault_injection_tag_row.tscn")

@onready var _group_selector: OptionButton = $Layout/Toolbar/GroupSelector
@onready var _refresh_button: Button = $Layout/Toolbar/Refresh
@onready var _clear_all_button: Button = $Layout/Toolbar/ClearAll
@onready var _tag_list: VBoxContainer = $Layout/ScrollContainer/TagList
@onready var _empty_label: Label = $Layout/EmptyLabel
@onready var _clear_all_confirm: ConfirmationDialog = $ClearAllConfirm

var _refresh_timer: Timer


func _ready() -> void:
	_refresh_button.pressed.connect(_refresh_tag_list)
	_clear_all_button.pressed.connect(_clear_all_confirm.popup_centered)
	_clear_all_confirm.confirmed.connect(_on_clear_all_confirmed)
	_group_selector.item_selected.connect(_on_group_selected)

	# Tags only exist once parts register them at simulation start (there's
	# no static/design-time tag list to read instead -- see plan notes), and
	# forced state can change from elsewhere (e.g. a script calling
	# force_tag() directly), so this polls rather than relying solely on
	# manual refresh. 1s is frequent enough to feel live without hammering
	# the editor process.
	_refresh_timer = Timer.new()
	_refresh_timer.wait_time = 1.0
	_refresh_timer.autostart = true
	_refresh_timer.timeout.connect(_refresh_tag_list)
	add_child(_refresh_timer)

	_refresh_group_list()
	_refresh_tag_list()


func _refresh_group_list() -> void:
	var previously_selected := ""
	if _group_selector.item_count > 0 and _group_selector.selected >= 0:
		previously_selected = _group_selector.get_item_text(_group_selector.selected)

	_group_selector.clear()
	if not Engine.has_singleton("OIPComms"):
		return

	var groups: Array = OIPComms.get_tag_groups()
	for i in groups.size():
		_group_selector.add_item(str(groups[i]))
		if str(groups[i]) == previously_selected:
			_group_selector.select(i)


func _on_group_selected(_index: int) -> void:
	_refresh_tag_list()


func _current_group() -> String:
	if _group_selector.item_count == 0 or _group_selector.selected < 0:
		return ""
	return _group_selector.get_item_text(_group_selector.selected)


func _refresh_tag_list() -> void:
	_refresh_group_list()

	for child in _tag_list.get_children():
		child.queue_free()

	var group_name := _current_group()
	if group_name.is_empty() or not Engine.has_singleton("OIPComms"):
		_empty_label.visible = true
		_empty_label.text = "No tag groups registered yet -- run the simulation first."
		return

	var tags: Array = OIPComms.get_registered_tags(group_name)
	if tags.is_empty():
		_empty_label.visible = true
		_empty_label.text = "No tags registered in '%s' yet." % group_name
		return

	_empty_label.visible = false
	tags.sort()
	for tag_name in tags:
		var row := TAG_ROW.instantiate()
		_tag_list.add_child(row)
		row.setup(group_name, str(tag_name))


func _on_clear_all_confirmed() -> void:
	if not Engine.has_singleton("OIPComms"):
		return
	# Global, no argument -- every tag group, not just the selected one.
	# This is the actual panic button; a confirm dialog guards it since one
	# mis-click wipes every armed test condition across the whole project.
	OIPComms.clear_all_forced_tags()
	_refresh_tag_list()
