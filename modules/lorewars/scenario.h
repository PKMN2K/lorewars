// SPDX-License-Identifier: MIT
// This header has no Godot or simulation dependencies. Both the module and the
// command-line adapter use the same bounds checks and tile coordinates.
#pragma once

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <vector>

namespace lorewars {
struct Placement {
	uint16_t x, y, type;
	uint8_t owner;
};

struct Scenario {
	int width = 0;
	int height = 0;
	int tileset = 0;
	int version = 0;
	std::vector<uint16_t> tiles;
	std::vector<Placement> placements;

	static uint16_t read16(const uint8_t *p) {
		return uint16_t(p[0]) | uint16_t(p[1]) << 8;
	}

	// Only simple, linear scenario chunks are supported. Never interpret
	// negative sizes as jumps, or use map-supplied sizes to allocate first.
	const char *decode(const uint8_t *data, size_t size) {
		if (!data || !size || size > 32 * 1024 * 1024) {
			return "Expected a nonempty CHK file of at most 32 MiB.";
		}
		Scenario next;
		const uint8_t *terrain = nullptr;
		size_t terrain_size = 0;
		size_t count = 0;
		while (size) {
			if (size < 8 || ++count > 65536) {
				return "Incomplete or excessive CHK headers.";
			}
			const uint8_t *p = data + 8;
			size_t n = read16(data + 4) | (uint32_t(read16(data + 6)) << 16);
			if (n > size - 8) {
				return "CHK chunk extends beyond file.";
			}
			if (!std::memcmp(data, "DIM ", 4)) {
				if (n != 4 || next.width) {
					return "Invalid or duplicate DIM chunk.";
				}
				next.width = read16(p);
				next.height = read16(p + 2);
				if (!next.width || !next.height || next.width > 256 || next.height > 256) {
					return "Map dimensions must be 1 to 256 tiles per side.";
				}
			} else if (!std::memcmp(data, "ERA ", 4)) {
				if (n != 2) {
					return "Invalid ERA chunk.";
				}
				next.tileset = read16(p) & 7;
			} else if (!std::memcmp(data, "VER ", 4)) {
				if (n != 2) {
					return "Invalid VER chunk.";
				}
				next.version = read16(p);
			} else if (!std::memcmp(data, "MTXM", 4)) {
				if (terrain) {
					return "Layered MTXM chunks are unsupported.";
				}
				terrain = p;
				terrain_size = n;
			} else if (!std::memcmp(data, "UNIT", 4)) {
				if (n % 36 || next.placements.size() + n / 36 > 16384) {
					return "Invalid or excessive UNIT records.";
				}
				for (size_t i = 0; i < n; i += 36) {
					next.placements.push_back({ read16(p + i + 4), read16(p + i + 6), read16(p + i + 8), p[i + 16] });
				}
			}
			size -= 8 + n;
			data = p + n;
		}
		if (!next.width || !terrain || terrain_size != size_t(next.width * next.height * 2)) {
			return "DIM and MTXM must describe the same complete map.";
		}
		for (size_t i = 0; i < terrain_size; i += 2) {
			next.tiles.push_back(read16(terrain + i));
		}
		*this = std::move(next);
		return nullptr;
	}
};

// Deterministic breadth-first routing on a row-major, caller-supplied
// passability mask. Do not confuse a CHK terrain index with collision data.
inline std::vector<int> route(const uint8_t *blocked, size_t count, int width, int from, int to) {
	if (!blocked || width < 1 || width > 256 || !count || count > size_t(width * 256) ||
			count % width || from < 0 || to < 0 || size_t(from) >= count || size_t(to) >= count ||
			blocked[from] || blocked[to]) {
		return {};
	}
	std::vector<int> parent(count, -1);
	std::vector<int> queue{ from };
	parent[from] = from;
	for (size_t i = 0; i < queue.size() && parent[to] == -1; ++i) {
		int at = queue[i];
		const int candidates[4] = { at - width, at % width == width - 1 ? -1 : at + 1,
			at + width, at % width == 0 ? -1 : at - 1 };
		for (int next : candidates) {
			if (next >= 0 && size_t(next) < count && !blocked[next] && parent[next] == -1) {
				parent[next] = at;
				queue.push_back(next);
			}
		}
	}
	if (parent[to] == -1) {
		return {};
	}
	std::vector<int> path;
	for (int at = to; at != from; at = parent[at]) {
		path.push_back(at);
	}
	path.push_back(from);
	std::reverse(path.begin(), path.end());
	return path;
}
} // namespace lorewars
