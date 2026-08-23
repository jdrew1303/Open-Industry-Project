@tool
extends Node

## Simplified OEE (Overall Equipment Effectiveness) tracker.
##
## OEE = Availability x Performance x Quality, computed from simple global
## counters for the whole simulation -- not broken down per line/station.
## Each metric below documents where it deliberately simplifies the
## textbook formula; treat this as "good enough to compare scenarios and
## spot regressions", not a certified OEE calculation.
##
## Fed by:
##  - Simulation.started / Simulation.stopped (Availability)
##  - record_production(), called by Despawner when an item leaves the
##    system (Quality, Performance)
## Read by OEEDashboard (parts/OEEDashboard.tscn), or any other script via
## get_metrics() / the individual metric functions.

signal production_recorded(is_reject: bool)
signal metrics_reset

## Where the incremental, append-only event log is written. One row per
## start/stop/production event, timestamped -- this is the detailed trail;
## export_report() below is the on-demand summary snapshot. user:// because
## this needs to be writable from an exported build, not just the editor.
const EVENT_LOG_PATH: String = "user://oee_data/oee_events.csv"

## Target/ideal cycle time per unit, in seconds, used by performance().
## There's no auto-detection -- set this to your line's real target cycle
## time. OEEDashboard exposes this as an editable @export and pushes it
## here; safe to set directly from other code too.
var ideal_cycle_time_seconds: float = 1.0

var good_count: int = 0
var reject_count: int = 0

var _run_time_usec: int = 0            # accumulated across completed run segments
var _run_segment_start_usec: int = -1  # -1 == not currently running
var _first_start_usec: int = -1        # -1 == simulation has never started this session
var _event_log_dir_ready: bool = false


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	Simulation.started.connect(_on_simulation_started)
	Simulation.stopped.connect(_on_simulation_ended)


func _exit_tree() -> void:
	if Simulation.started.is_connected(_on_simulation_started):
		Simulation.started.disconnect(_on_simulation_started)
	if Simulation.stopped.is_connected(_on_simulation_ended):
		Simulation.stopped.disconnect(_on_simulation_ended)


func _on_simulation_started() -> void:
	var now := Time.get_ticks_usec()
	if _first_start_usec < 0:
		_first_start_usec = now
	_run_segment_start_usec = now
	_log_event("start")


func _on_simulation_ended() -> void:
	_close_run_segment()
	_log_event("stop")


func _close_run_segment() -> void:
	if _run_segment_start_usec >= 0:
		_run_time_usec += Time.get_ticks_usec() - _run_segment_start_usec
		_run_segment_start_usec = -1


## Called by Despawner (or anything else marking an item's run through the
## line as finished) when a unit completes. is_reject marks it as a quality
## failure rather than a good unit.
func record_production(is_reject: bool = false) -> void:
	if is_reject:
		reject_count += 1
	else:
		good_count += 1
	_log_event("production", is_reject)
	production_recorded.emit(is_reject)


## Zeroes every counter and restarts the Availability clock. Does not touch
## the on-disk event log -- that's an append-only history, resetting the
## live counters doesn't erase what already happened.
func reset() -> void:
	good_count = 0
	reject_count = 0
	_run_time_usec = 0
	_run_segment_start_usec = Time.get_ticks_usec() if Simulation.is_running() else -1
	_first_start_usec = _run_segment_start_usec
	metrics_reset.emit()


func total_count() -> int:
	return good_count + reject_count


func run_time_seconds() -> float:
	var usec := _run_time_usec
	if _run_segment_start_usec >= 0:
		usec += Time.get_ticks_usec() - _run_segment_start_usec
	return usec / 1_000_000.0


func elapsed_seconds() -> float:
	if _first_start_usec < 0:
		return 0.0
	return (Time.get_ticks_usec() - _first_start_usec) / 1_000_000.0


## Availability = run time / total elapsed time since the simulation first
## started this session. Deliberate simplification of the textbook formula
## (run time / *planned production* time): nothing here models scheduled
## non-production time like breaks or planned maintenance, so every stopped
## second counts against Availability, whether or not it "should" have.
func availability() -> float:
	var elapsed := elapsed_seconds()
	if elapsed <= 0.0:
		return 0.0
	return clampf(run_time_seconds() / elapsed, 0.0, 1.0)


## Quality = good units / total units. Reads as a hopeful 1.0 (rather than
## 0/0) before anything has been produced yet.
func quality() -> float:
	var total := total_count()
	if total <= 0:
		return 1.0
	return float(good_count) / float(total)


## Performance = (ideal cycle time x total units) / run time, clamped to
## [0, 1] -- running faster than the ideal cycle time caps at 100% rather
## than reporting over. Meaningless until ideal_cycle_time_seconds is set to
## something real (default 1.0 is just a placeholder).
func performance() -> float:
	var run_time := run_time_seconds()
	if run_time <= 0.0:
		return 0.0
	return clampf((ideal_cycle_time_seconds * total_count()) / run_time, 0.0, 1.0)


func oee() -> float:
	return availability() * performance() * quality()


func get_metrics() -> Dictionary:
	return {
		"availability": availability(),
		"performance": performance(),
		"quality": quality(),
		"oee": oee(),
		"good_count": good_count,
		"reject_count": reject_count,
		"total_count": total_count(),
		"run_time_seconds": run_time_seconds(),
		"elapsed_seconds": elapsed_seconds(),
		"ideal_cycle_time_seconds": ideal_cycle_time_seconds,
	}


## Writes a one-shot JSON snapshot (current totals + computed metrics) to
## `path`. Fails cleanly -- prints an error and returns the Godot Error
## code -- on an unwritable path rather than crashing.
func export_report(path: String = "user://oee_report.json") -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		var err := FileAccess.get_open_error()
		push_error("OEETracker.export_report: could not open '%s' for writing (%s)" % [path, error_string(err)])
		return err
	var snapshot := get_metrics()
	snapshot["generated_at_unix"] = Time.get_unix_time_from_system()
	file.store_string(JSON.stringify(snapshot, "\t"))
	file.close()
	return OK


func _log_event(kind: String, is_reject: bool = false) -> void:
	if Engine.is_editor_hint():
		return
	if not _event_log_dir_ready:
		var dir := EVENT_LOG_PATH.get_base_dir()
		if not DirAccess.dir_exists_absolute(dir):
			DirAccess.make_dir_recursive_absolute(dir)
		_event_log_dir_ready = true

	var file_exists := FileAccess.file_exists(EVENT_LOG_PATH)
	var file := FileAccess.open(EVENT_LOG_PATH, FileAccess.READ_WRITE if file_exists else FileAccess.WRITE)
	if file == null:
		push_error("OEETracker: could not open event log '%s' (%s)" % [EVENT_LOG_PATH, error_string(FileAccess.get_open_error())])
		return
	if file_exists:
		file.seek_end()
	else:
		file.store_line("timestamp_unix,event,is_reject,good_count,reject_count")
	file.store_line("%f,%s,%s,%d,%d" % [Time.get_unix_time_from_system(), kind, is_reject, good_count, reject_count])
	file.close()
