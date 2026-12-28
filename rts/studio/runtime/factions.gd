# SPDX-License-Identifier: MIT
# Each team gets its own production and research menus, including in mirror matches.
extends "abilities.gd"

var start_error := ""
var choices := []

func configure_factions(doc: Dictionary) -> void:
	if not doc.has("factions"):
		return
	var db := Factions.index(doc.factions)
	var picks: Array=doc.assignments if choices.is_empty() else choices
	if picks.size()!=doc.assignments.size():
		start_error="Choose a race for each team."
		return
	for team in picks.size():
		var id: int=picks[team]
		if id<0:
			continue
		if not db.has(id):
			start_error="Unknown race for team %d."%team
			return
		var f: Dictionary=db[id].duplicate(true)
		f.merge({"train":{},"build":[],"labs":{},"titles":{},"army":[],"next_unit":0,
			"needs_gas":false,"available":{},"gates":{}})
		f.gate_levels={}
		f.rules=f.get("rules",Factions.Extensions.DEFAULTS)
		profiles[team]=f
		races[team]=f.id
		credits[team]=f.minerals
		gas[team]=f.gas
		var own := {}
		team_types[team]=own
		for row in f.members:
			var kind: int=row[0]
			var t: Dictionary=types[kind]
			# Construction follows the standard worker rules even on scenario overlays.
			if kind in [f.hq,f.worker] or t.race!=Rules.TERRAN or t.building:
				t=t.duplicate(true)
				t.race=Rules.TERRAN
				t.power=t.building and f.rules.terrain==1 and kind not in [f.hq,f.rules.supply,f.rules.refinery]
				t.machine=true
				t.regen=false
				t.depot=kind==f.hq
				t.refinery=kind==f.rules.refinery
				t.worker=kind==f.worker
				own[kind]=t
			if kind==f.hq or kind==f.worker or t.producer<0:
				continue
			f.available[kind]=true
			if t.gas>0:
				f.needs_gas=true
			if not t.building and not t.ground.is_empty():
				f.army.append(kind)
			if row[2]>=0:
				f.gates[kind]=row[2]
			if t.building:
				f.build.append(kind)
			else:
				f.train.get_or_add(Factions.site(f,t.producer),[]).append(kind)
		f.train.get_or_add(f.hq,[]).append(f.worker)
		f.available[f.worker]=true
		if f.rules.soldier in f.army:
			f.army.erase(f.rules.soldier)
			f.army.push_front(f.rules.soldier)
		if f.rules.supply!=109 or f.rules.refinery!=110:
			f.build.append(f.hq)
			f.available[f.hq]=true
		for kind in [f.rules.supply,f.rules.refinery]:
			if kind not in Factions.UTILITIES:
				continue
			f.build.append(kind)
			f.available[kind]=true
		for tech in f.research:
			var u: Dictionary=upgrades[tech]
			f.labs.get_or_add(Factions.site(f,u.researcher),[]).append(tech)
			f.titles[tech]=u.name
			f.gate_levels[tech]=u.levels
			if u.gas or u.gas_step:
				f.needs_gas=true

func deploy_factions(starts: Dictionary) -> void:
	# Reserve all headquarters before finding space for any mobile troops.
	var bases := {}
	for team in profiles:
		var f: Dictionary=profiles[team]
		if passive.has(team):
			start_error="Owner %d is passive. Choose Map default for this owner."%team
			return
		for a in actors:
			if a.team==team and a.type==f.hq:
				bases[team]=a.cell
				break
		if not bases.has(team):
			if not starts.has(team):
				start_error="%s needs a start location or a placed %s for owner %d."%[f.name,types[f.hq].name,team]
				return
			var at := nearby(starts[team],false,6)
			if at<0 or spawn(f.hq,team,at)<0:
				start_error="No space for the "+f.name+" headquarters."
				return
			bases[team]=at
	for team in profiles:
		var f: Dictionary=profiles[team]
		var at: int=bases[team]
		if team==player:
			start=at
			selected.clear()
		for row in [[f.worker,f.workers]]+f.members:
			for i in row[1]:
				var id := spawn(row[0],team,at)
				if id<0:
					start_error="No room near the "+f.name+" headquarters for the starting force."
					return
				if team==player and row[0]!=f.worker and selected.size()<MAX_GROUP:
					selected.append(id)
		if team==player and selected.is_empty():
			selected.append(ground[at])
