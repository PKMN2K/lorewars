// SPDX-License-Identifier: MIT
#include "register_types.h"
#include "scenario.h"

#include "core/object/class_db.h"
#include "core/object/ref_counted.h"

class RTSScenario : public RefCounted {
	GDCLASS(RTSScenario, RefCounted);

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("decode_chk", "bytes"), &RTSScenario::decode_chk);
		ClassDB::bind_method(D_METHOD("find_route", "blocked", "width", "from_index", "to_index"), &RTSScenario::find_route);
	}

public:
	Dictionary decode_chk(const PackedByteArray &p_bytes) const {
		Dictionary out;
		lorewars::Scenario map;
		const char *problem = map.decode(p_bytes.ptr(), p_bytes.size());
		if (problem) {
			out["error"] = String::utf8(problem);
			return out;
		}
		out["width"] = map.width;
		out["height"] = map.height;
		out["version"] = map.version;
		out["tileset"] = map.tileset;
		PackedInt32Array tiles;
		tiles.resize(map.tiles.size());
		std::copy(map.tiles.begin(), map.tiles.end(), tiles.ptrw());
		out["tiles"] = tiles;
		Array placements;
		for (const lorewars::Placement &record : map.placements) {
			Array row;
			row.push_back(record.x);
			row.push_back(record.y);
			row.push_back(record.type);
			row.push_back(record.owner);
			placements.push_back(row);
		}
		out["placements"] = placements;
		return out;
	}

	PackedInt32Array find_route(const PackedByteArray &p_blocked, int p_width, int p_from, int p_to) const {
		const auto path = lorewars::route(p_blocked.ptr(), p_blocked.size(), p_width, p_from, p_to);
		PackedInt32Array result;
		if (!path.empty()) {
			result.resize(path.size());
			std::copy(path.begin(), path.end(), result.ptrw());
		}
		return result;
	}
};

void initialize_lorewars_module(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(RTSScenario);
	}
}

void uninitialize_lorewars_module(ModuleInitializationLevel p_level) {}
