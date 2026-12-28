# SPDX-License-Identifier: GPL-3.0-or-later
"""Encoder for the N64 BOLT stream understood by the pinned bolt_audit decoder."""
from array import array
from collections import deque


def _digits(value, width, tag):
    result = bytearray()
    while value:
        result.append(tag | (value & ((1 << width) - 1)))
        value >>= width
    return result[::-1]


def _literal(data):
    if not data:
        return b""
    field = len(data) - 1
    return _digits(field >> 4, 5, 0xA0) + bytes([0x80 | (field & 15)]) + data


def _reference(distance, count):
    # Each prefix contributes one extra output byte. Try both independent
    # and shared extensions, keeping the shortest legal representation.
    offset = distance - 1
    best = None
    for shared in (0, 1):
        upper = offset >> (4 + 2 * shared)
        off_bytes = (upper.bit_length() + 5) // 6
        if off_bytes > 2:
            continue
        size = count - 2 - shared - off_bytes
        length_bytes = 0
        while size >= 1 << (3 + 2 * shared + 5 * length_bytes):
            length_bytes += 1
            size -= 1
        if size < 0:
            continue
        # The cartridge decoder only recognizes a shared extension as the
        # FIRST opcode. The offline audit decoder also accepts other orders.
        code = bytearray()
        if shared:
            code.append(0x90 | (((offset >> (4 + 6*off_bytes)) & 3) << 2)
                        | ((size >> (3 + 5*length_bytes)) & 3))
        for shift in reversed(range(off_bytes)):
            code.append(0xC0 | ((offset >> (4 + shift*6)) & 63))
        for shift in reversed(range(length_bytes)):
            code.append(0xA0 | ((size >> (3 + shift*5)) & 31))
        code.append(((size & 7) << 4) | (offset & 15))
        if best is None or len(code) < len(best):
            best = bytes(code)
    return best


def _span(data, a, b, length):
    limit = len(data) - b
    while length < min(32, limit) and data[a + length] == data[b + length]:
        length += 1
    if length < 32:
        return length
    # Long blank regions and duplicate CHK layers are common.
    step = 32
    while length + step <= limit and data[a + length:a + length + step] == data[b + length:b + length + step]:
        length += step
        step *= 2
    while step:
        if length + step <= limit and data[a + length:a + length + step] == data[b + length:b + length + step]:
            length += step
        step //= 2
    return length


def _limits(offset_bits):
    # Maximum run at each encoded byte cost for this distance class.
    caps = []
    for cost in range(1, 10):
        options = [3 + 2 * shared + 5 * (cost - 1 - shared - extra)
                   for shared in (0, 1)
                   for extra in [max(0, (offset_bits - 4 - shared * 2 + 5) // 6)]
                   if extra <= 2 and extra + shared < cost]
        caps.append(cost + (1 << max(options)) if options else 0)
    return caps


_LIMITS = [_limits(bits) for bits in range(25)]


def encode(data, depth=48):
    """Find a cheap token path with bounded hash chains and long-match shortcuts."""
    data = bytes(data)
    n = len(data)
    if not 0 < n <= 8 * 1024 * 1024:
        raise ValueError("Expected a nonempty CHK up to 8 MiB")
    last, prev = {}, array("i")
    for i in range(n):
        key = data[i:i + 3]
        prev.append(last.get(key, -1))
        last[key] = i
    del last
    cost = [2 * n + 10] * (n + 1)
    cost[0] = 0
    prior = array("I", [0]) * (n + 1)
    distance = array("I", [0]) * (n + 1)
    # Literal runs of 1..16 or 17..512 bytes. Maintain the cheapest
    # predecessor in each window rather than rescanning every possible length.
    queues = [(deque(), 1, 16, 1), (deque(), 17, 512, 2)]
    i = restart = 0
    while i <= n:
        for q, low, high, overhead in queues:
            j = i - low
            if j < restart:
                continue
            while q and cost[q[-1]] - q[-1] >= cost[j] - j:
                q.pop()
            q.append(j)
            if q[0] < i - high:
                q.popleft()
            j = q[0]
            score = cost[j] + overhead + i - j
            if score < cost[i]:
                cost[i], prior[i], distance[i] = score, j, 0
        if i == n:
            break
        best = 1
        if i + 2 <= n:
            p = data.rfind(data[i:i + 2], max(0, i - 16), i + 1)
            if p != -1:
                best = 2
                if cost[i] + 1 < cost[i + 2]:
                    cost[i + 2], prior[i + 2], distance[i + 2] = cost[i] + 1, i, i - p
        p = prev[i]
        for _ in range(depth):
            if p < 0 or i - p > 262144 or i + best >= n:
                break
            if data[p + best] == data[i + best]:
                length = _span(data, p, i, 3)
                if length > best:
                    # Nearer matches already cover every shorter length.
                    caps = _LIMITS[(i - p - 1).bit_length()]
                    for size, limit in enumerate(caps, 1):
                        if limit <= best:
                            continue
                        score = cost[i] + size
                        end = min(length, limit)
                        for dest in range(i + max(best + 1, size + 1), i + min(36, end) + 1):
                            if score < cost[dest]:
                                cost[dest], prior[dest], distance[dest] = score, i, i - p
                        if end > 36 and score < cost[i + end]:
                            cost[i + end], prior[i + end], distance[i + end] = score, i, i - p
                        best = end
                        if end == length:
                            break
                    if best >= 256:
                        break
            p = prev[p]
        if best >= 128:
            i += best
            restart = i
            for q, *_ in queues:
                q.clear()
        else:
            i += 1
    parts = []
    while i:
        j = prior[i]
        parts.append(_reference(distance[i], i - j) if distance[i] else _literal(data[j:i]))
        i = j
    return b"".join(reversed(parts))
