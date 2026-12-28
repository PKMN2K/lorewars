# SPDX-License-Identifier: MIT
all: runtime.rdk
BUILD_DIR = build
include $(N64_INST)/include/n64.mk

lorewars.z64: N64_ROM_TITLE = "LoreWars 64"
$(BUILD_DIR)/lorewars.elf: $(BUILD_DIR)/main.o

runtime.rdk: lorewars.z64
	$(N64_TOOL) --toc --title "LoreWars 64" --region E --output $(BUILD_DIR)/player.bin --align 256 $(BUILD_DIR)/lorewars.elf.stripped
	python3 -c 'from pathlib import Path; import hashlib; b=Path("$(BUILD_DIR)/player.bin").read_bytes(); assert len(b)<=0x101000; Path("$@").write_bytes(b+hashlib.sha256(b).digest())'

clean:
	rm -rf $(BUILD_DIR) lorewars.z64 runtime.rdk

.PHONY: all clean
-include $(wildcard $(BUILD_DIR)/*.d)
