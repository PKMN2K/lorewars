# SPDX-License-Identifier: MIT
# Ordered, bounded effects. The controls edit the Object Editor draft only.
extends VBoxContainer

const Skills := preload("res://ability_defs.gd")
var sequence := []
var rows := []

func control_button(parent: Control,title: String,hint: String,fn: Callable) -> Button:
	var b := Button.new()
	b.text=title
	b.tooltip_text=hint
	b.pressed.connect(fn)
	parent.add_child(b)
	return b

func choice(parent: Control,items: Array,index: int) -> OptionButton:
	var box := OptionButton.new()
	box.fit_to_longest_item=false
	box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	box.custom_minimum_size.x=146
	for item in items:
		box.add_item(item)
	box.select(index)
	parent.add_child(box)
	return box

func rebuild() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	rows.clear()
	for i in sequence.size():
		add_effect_row(i)
	var footer := HBoxContainer.new()
	add_child(footer)
	var add := control_button(footer,"+ Add effect","Run after the preceding effect.",append_step)
	add.disabled=sequence.size()>=Skills.MAX_STEPS
	var hint := Label.new()
	hint.text="   %d of %d    ·    Delays count from impact, then from the previous step."%[sequence.size(),Skills.MAX_STEPS]
	hint.add_theme_font_size_override("font_size",13)
	hint.add_theme_color_override("font_color",Color("a9c2d3"))
	footer.add_child(hint)

func add_effect_row(i: int) -> void:
	var entry: Dictionary=sequence[i]
	var panel := PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color=Color("192f40")
	bg.set_content_margin_all(8)
	bg.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel",bg)
	add_child(panel)
	var inner := VBoxContainer.new()
	panel.add_child(inner)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	inner.add_child(row)
	var label := Label.new()
	label.text="%02d "%(i+1)
	label.add_theme_color_override("font_color",Color("6fe3c1"))
	row.add_child(label)
	var op := choice(row,Skills.EFFECTS,entry.op)
	var who := choice(row,Skills.RECIPIENTS,entry.who)
	control_button(row,"↑","Move earlier",move_step.bind(i,-1)).disabled=i==0
	control_button(row,"↓","Move later",move_step.bind(i,1)).disabled=i==sequence.size()-1
	control_button(row,"Remove","Delete this effect",remove_step.bind(i)).disabled=sequence.size()==1
	var numbers := HBoxContainer.new()
	inner.add_child(numbers)
	var fields := {"op":op,"who":who}
	rows.append(fields)
	for key in ["amount","delay","duration","radius"]:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		numbers.add_child(cell)
		var caption := Label.new()
		caption.text={"amount":"Amount","delay":"Delay (ticks)","duration":"Duration (ticks)","radius":"Radius (tiles)"}[key]
		caption.add_theme_font_size_override("font_size",13)
		caption.add_theme_color_override("font_color",Color("afc6d6"))
		cell.add_child(caption)
		var spin := SpinBox.new()
		spin.min_value=Skills.STEP[key][0]
		spin.max_value=Skills.STEP[key][1]
		spin.value=entry[key]
		spin.value_changed.connect(set_value.bind(entry,key))
		cell.add_child(spin)
		fields[key]=spin
	op.item_selected.connect(set_option.bind(i,"op"))
	who.item_selected.connect(set_option.bind(i,"who"))
	update_row(i)

func set_value(n: float,entry: Dictionary,key: String) -> void:
	entry[key]=int(n)

func set_option(n: int,i: int,key: String) -> void:
	sequence[i][key]=n
	update_row(i)

func update_row(i: int) -> void:
	rows[i].duration.editable=sequence[i].op in Skills.TIMED
	rows[i].radius.editable=sequence[i].who>=2
	rows[i].amount.tooltip_text="Pixels per simulation tick" if sequence[i].op in [5,7] else "Points per hit" if sequence[i].op==6 else "Points"

func collect() -> void:
	for i in rows.size():
		for key in Skills.STEP:
			var input: Control=rows[i][key]
			if input is SpinBox and input.get_line_edit().has_focus():
				input.apply()
			sequence[i][key]=int(input.value) if input is SpinBox else input.selected

func append_step() -> void:
	if sequence.size()>=Skills.MAX_STEPS:
		return
	collect()
	sequence.append(Skills.step(0,10,sequence.back().who,12))
	rebuild()

func move_step(i: int,delta: int) -> void:
	if i+delta>=0 and i+delta<sequence.size():
		collect()
		var entry: Dictionary=sequence.pop_at(i)
		sequence.insert(i+delta,entry)
		rebuild()

func remove_step(i: int) -> void:
	if sequence.size()>1:
		collect()
		sequence.remove_at(i)
		rebuild()
