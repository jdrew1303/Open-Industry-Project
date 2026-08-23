@tool
class_name OEEDashboard
extends CanvasLayer

## Runtime HUD overlay showing live OEE numbers from the OEETracker
## autoload. Drop this into a level like any other part; it has no effect
## on simulation logic, it just reads and displays OEETracker's counters.

## Target/ideal cycle time per unit, in seconds -- pushed into
## OEETracker.ideal_cycle_time_seconds on change. There's no
## auto-detection; set this to your line's real target cycle time.
@export var ideal_cycle_time_seconds: float = 1.0:
	set(value):
		ideal_cycle_time_seconds = value
		if not Engine.is_editor_hint() and is_inside_tree():
			OEETracker.ideal_cycle_time_seconds = value

## How often the displayed numbers refresh, in seconds. Metrics are cheap
## to compute (a handful of subtractions/divisions), so this is about
## readability, not performance.
@export_range(0.1, 5.0, 0.1, "suffix:s") var update_interval_seconds: float = 0.5

## Path export_report() writes to when the Export button is pressed.
@export var export_path: String = "user://oee_report.json"

@onready var _oee_value: Label = %OEEValue
@onready var _availability_value: Label = %AvailabilityValue
@onready var _performance_value: Label = %PerformanceValue
@onready var _quality_value: Label = %QualityValue
@onready var _good_value: Label = %GoodValue
@onready var _reject_value: Label = %RejectValue
@onready var _run_time_value: Label = %RunTimeValue
@onready var _export_button: Button = %ExportButton
@onready var _reset_button: Button = %ResetButton
@onready var _status_label: Label = %StatusLabel

var _accum: float = 0.0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	OEETracker.ideal_cycle_time_seconds = ideal_cycle_time_seconds
	_export_button.pressed.connect(_on_export_pressed)
	_reset_button.pressed.connect(_on_reset_pressed)
	_refresh()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_accum += delta
	if _accum < update_interval_seconds:
		return
	_accum = 0.0
	_refresh()


func _refresh() -> void:
	var m: Dictionary = OEETracker.get_metrics()
	_oee_value.text = _pct(m.oee)
	_availability_value.text = _pct(m.availability)
	_performance_value.text = _pct(m.performance)
	_quality_value.text = _pct(m.quality)
	_good_value.text = str(m.good_count)
	_reject_value.text = str(m.reject_count)
	_run_time_value.text = "%.0fs" % m.run_time_seconds


func _pct(value: float) -> String:
	return "%.1f%%" % (value * 100.0)


func _on_export_pressed() -> void:
	var err := OEETracker.export_report(export_path)
	if err == OK:
		_status_label.text = "Exported to " + export_path
	else:
		_status_label.text = "Export failed (" + error_string(err) + ")"


func _on_reset_pressed() -> void:
	OEETracker.reset()
	_refresh()
	_status_label.text = "Counters reset."
