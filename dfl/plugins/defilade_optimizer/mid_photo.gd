extends "res://scripts/core/mid_photo.gd"

func _init(g) -> void:
	super(g)

func _shoot() -> void:
	# No tile can win the native priority search between refreshes on a clean atlas.
	# Never skip an outstanding copy, a missing tile or a damage update.
	if not warming and _batch.is_empty() and _left == 0 and _dirty.is_empty():
		if _every == 0 or _frames - _low_at < _every:
			return
	super._shoot()
