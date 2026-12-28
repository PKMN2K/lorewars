# SPDX-License-Identifier: MIT
# Save the oldest project schema capable of representing all active features.
extends RefCounted

static func refresh(doc: Dictionary) -> void:
	if not doc.has("schema"):
		return
	doc.schema=9 if preload("res://harvest_defs.gd").enabled(doc) else 8 if preload("res://race_extensions.gd").enabled(doc) else 7 if doc.has("mission") else 6 if doc.has("factions") else 5 if doc.has("abilities") else 4 if doc.has("sprites") else 3
