# SPDX-License-Identifier: GPL-3.0-or-later
"""Resident unit registry and sprite hooks for the verified US cartridge."""
import struct

BANK = 0x03000000
BASE = 0x80169000
DEFS = BASE + 0x1000
LIVE = 0x80170000
ART = 0x80180000
LIMIT = ART + 192 * 1024
FIRST = 256
MAX_TYPES = 64
STRIDE = 32


def checksum(image):
    """Update the 6102 cartridge checksums after changing executable sections."""
    mask = 0xffffffff
    a = b = c = d = e = f = 0xf8ca4ddc
    for word, in struct.iter_unpack(">I", memoryview(image)[0x1000:0x101000]):
        f += word
        d += f >> 32
        f &= mask
        c ^= word
        k = word & 31
        rot = ((word << k) | (word >> (32-k))) & mask
        e = (e + rot) & mask
        b ^= rot if b > word else (f ^ word)
        a += e ^ word
    return struct.pack(">II", (f ^ d ^ c) & mask, (e ^ b ^ a) & mask)


def jump(target, link=True):
    return (0x0c000000 if link else 0x08000000) | (target >> 2 & 0x3ffffff)


def assemble(source, start):
    """Small fixed MIPS III subset. All delay slots are explicit."""
    reg = {v: i for i, v in enumerate(
        "zero at v0 v1 a0 a1 a2 a3 t0 t1 t2 t3 t4 t5 t6 t7 s0 s1 s2 s3 s4 s5 s6 s7 t8 t9 k0 k1 gp sp fp ra".split())}
    imm = dict(addiu=9, sltiu=11, andi=12, ori=13, lw=35, lbu=36, lhu=37,
               sw=43, sh=41, sb=40)
    labels = {}
    rows = []
    for line in source.splitlines():
        code = line.split("#", 1)[0].strip()
        if code.endswith(":"):
            labels[code[:-1]] = len(rows)
        elif code:
            rows.append(code.split())
    out = bytearray()
    for i, (op, *args) in enumerate(rows):
        if op == "nop":
            w = 0
        elif op == "jr":
            w = reg[args[0]] << 21 | 8
        elif op in ("j", "jal"):
            dst = start + labels[args[0]] * 4 if args[0] in labels else int(args[0], 0)
            w = jump(dst, op == "jal")
        elif op in ("beq", "bne"):
            a, b, label = args
            w = (4 + (op == "bne")) << 26 | reg[a] << 21 | reg[b] << 16 | ((labels[label]-i-1) & 65535)
        elif op == "lui":
            w = 15 << 26 | reg[args[0]] << 16 | int(args[1], 0)
        else:
            dst, src, val = args
            if op == "addu":
                w = reg[src] << 21 | reg[val] << 16 | reg[dst] << 11 | 0x21
            elif op in ("sll", "srl"):
                w = reg[src] << 16 | reg[dst] << 11 | int(val) << 6 | (2 if op == "srl" else 0)
            else:
                w = imm[op] << 26 | reg[src] << 21 | reg[dst] << 16 | (int(val, 0) & 65535)
        out.extend(struct.pack(">I", w))
    return out, {name: start+index*4 for name, index in labels.items()}


def runtime(count):
    # The US sprite pool uses a 36-byte stride. Bits 2..13 uniquely index
    # 4096 consecutive sprites. Each live row is four words (sprite, actor,
    # cartridge ID, editor ID). LIVE - 4 holds the current placement descriptor.
    return assemble(f"""
    decode:
        # Temporarily present the behavior profile to the stock UNIT parser.
        lhu t0 a0 8
        addiu t0 t0 -{FIRST}
        sltiu t1 t0 {count}
        lui t2 {LIVE >> 16}
        beq t1 zero pass
        sw zero t2 -4
        sll t0 t0 5
        addiu t1 t2 {DEFS-LIVE}
        addu t1 t1 t0
        sw t1 t2 -4
        lhu t0 t1 2
        sh t0 a0 8
    pass:
        j 0x2caa8
        nop
    place:
        # Restore the extended CHK type even if creation returned null.
        addiu sp sp -24
        sw ra sp 20
        jal 0x2d35c
        sw a0 sp 16
        lui t2 {LIVE >> 16}
        lw t1 t2 -4
        beq t1 zero done
        lw t0 sp 16
        lhu t3 t1 0
        beq v0 zero done
        sh t3 t0 8
        lw t0 v0 12
        beq t0 zero done
        andi t4 t0 0x3ffc
        sll t4 t4 2
        addu t4 t4 t2
        sw t0 t4 0
        sw v0 t4 4
        sw t3 t4 8
        lw t0 t1 4
        sw t0 t4 12
    done:
        lw ra sp 20
        jr ra
        addiu sp sp 24
    reuse:
        # Invalidate the previous binding when a sprite pool slot is reused.
        andi t0 a0 0x3ffc
        sll t0 t0 2
        lui t1 {LIVE >> 16}
        addu t0 t0 t1
        j 0x120ae4
        sw zero t0 0
    image:
        # Replace the primary image only. Leave shadows and effects alone.
        lw t0 v1 56
        beq t0 zero native
        andi t1 t0 0x3ffc
        sll t1 t1 2
        lui t2 {LIVE >> 16}
        addu t1 t1 t2
        lw t2 t1 0
        bne t0 t2 native
        nop
        lw t2 t0 24
        bne v1 t2 native
        lw t3 t1 8
        addiu t3 t3 -{FIRST}
        sll t3 t3 5
        lui t2 {LIVE >> 16}
        addiu t2 t2 {DEFS-LIVE}
        addu t3 t3 t2
        lhu t2 t3 12
        bne a0 t2 native
        nop
        jr ra
        lw v0 t3 8
    native:
        j 0xf804
        nop
    name:
        # The selection panel receives an actor. Match both pointers.
        lw t0 a0 12
        beq t0 zero native_name
        andi t1 t0 0x3ffc
        sll t1 t1 2
        lui t2 {LIVE >> 16}
        addu t1 t1 t2
        lw t3 t1 0
        bne t0 t3 native_name
        lw t3 t1 4
        bne a0 t3 native_name
        lw t3 t1 8
        addiu t3 t3 -{FIRST}
        sll t3 t3 5
        addiu t2 t2 {DEFS-LIVE+15}
        jr ra
        addu v0 t3 t2
    native_name:
        j 0x138540
        nop
    """, BASE)


def install(image, bank, count):
    end = BASE + len(bank)
    if not 1 <= count <= MAX_TYPES or not ART < end <= LIMIT or end % 16:
        raise ValueError("N64 sprite bank exceeds its memory budget.")
    if BANK+len(bank) > len(image) or any(image[BANK:BANK+len(bank)]):
        raise ValueError("Expanded cartridge bank unavailable.")
    code, labels = runtime(count)
    if BASE+len(code) > DEFS:
        raise ValueError("Runtime overlaps the custom unit descriptors.")
    bank[:len(code)] = code
    # One-time loader lives in the empty destination of the initial units
    # table. The game's DAT loader overwrites it after heap initialization.
    boot, _ = assemble(f"""
        lui t0 {0xb000 + (BANK >> 16)}
        lui t1 {BASE >> 16 | 0x2000}
        ori t1 t1 {BASE & 65535}
        lui t2 {end >> 16 | 0x2000}
        ori t2 t2 {end & 65535}
    copy:
        lw t3 t0 0
        addiu t0 t0 4
        sw t3 t1 0
        addiu t1 t1 4
        bne t1 t2 copy
        nop
        j 0x95250
        nop
    """, 0x800c7e64)
    out = bytearray(image)

    def replace(offset, old, new):
        if struct.unpack_from(">I", out, offset)[0] != old:
            raise ValueError("Unsupported US program layout for expanded units.")
        struct.pack_into(">I", out, offset, new)

    # The main executable starts at ROM 0x1000 / RAM 0x80000400.
    # The sprite allocator is in a second segment with a different offset.
    if any(out[0xc8a64:0xc8a64+len(boot)]):
        raise ValueError("Unsupported US loader layout for expanded units.")
    replace(0xcf110+0xc00, 0x80168d20, end)  # first free heap address
    replace(0x2a804+0xc00, jump(0x95250), jump(0xc7e64))
    replace(0x2d8d8+0xc00, jump(0x2caa8), jump(labels["decode"]))
    replace(0x2d954+0xc00, jump(0x2d35c), jump(labels["place"]))
    replace(0x75b90+0xc00, jump(0x138540), jump(labels["name"]))
    replace(0xf918+0xc00, jump(0xf804), jump(labels["image"]))
    replace(0x120574-0x3c310, jump(0x120ae4), jump(labels["reuse"]))
    out[0xc8a64:0xc8a64+len(boot)] = boot
    out[BANK:BANK+len(bank)] = bank
    out[16:24] = checksum(out)
    return bytes(out)
