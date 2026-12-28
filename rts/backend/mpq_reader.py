# SPDX-License-Identifier: GPL-3.0-or-later
"""Read-only, local StormLib adapter. No code from a disc is loaded."""
import ctypes as C
from dataclasses import dataclass
from functools import lru_cache
import os
from pathlib import Path
import sys

P, U, S, B = C.c_void_p, C.c_uint32, C.c_char_p, C.c_bool
W = C.c_wchar_p if os.name == "nt" else S
NATIVE = "StormLib64.dll" if os.name == "nt" else "StormLibLinux.so"
ROOT = Path(__file__).resolve().parent / "disc_lib"


# The bundled StormLib builds use different SFILE_FIND_DATA layouts.
# On x64 the Windows DLL aligns its pointer after MAX_PATH (260 bytes)
# at offset 264. The Linux build uses a 1024-byte filename buffer.
_NAME_BYTES = {"win32": 260, "linux": 1024}


def _find_data_type(platform):
    class FindData(C.Structure):
        _fields_ = [("name", C.c_char * _NAME_BYTES[platform]), ("base", P)] + [
            (key, U) for key in ("hash", "block", "size", "flags", "stored", "lo", "hi", "locale")
        ] + [("reserved", C.c_ubyte * 2048)]

    return FindData


_Found = _find_data_type("win32" if os.name == "nt" else "linux")


@dataclass(frozen=True)
class Item:
    path: str
    size: int
    block: int
    locale: int = 0


def _path(p):
    return str(p) if os.name == "nt" else os.fsencode(p)


@lru_cache(maxsize=1)
def library():
    if sys.platform not in ("win32", "linux") or C.sizeof(P) != 8:
        raise ValueError("PC discs require Windows or Linux x64.")
    try:
        dll = C.CDLL(str(ROOT / NATIVE))
    except OSError as exc:
        raise ValueError("Missing StormLib. Restore backend/disc_lib.") from exc

    def bind(name, result, *args):
        f = getattr(dll, "SFile" + name)
        f.argtypes, f.restype = list(args), result
        return f

    bind("OpenArchive", B, W, U, U, C.POINTER(P))
    bind("CloseArchive", B, P)
    bind("AddListFile", U, P, W)
    bind("FindFirstFile", P, P, S, C.POINTER(_Found), W)
    bind("FindNextFile", B, P, C.POINTER(_Found))
    bind("FindClose", B, P)
    bind("OpenFileEx", B, P, S, U, C.POINTER(P))
    bind("GetFileSize", U, P, P)
    bind("GetFileInfo", B, P, U, P, U, P)
    bind("SetLocale", U, U)
    bind("ReadFile", B, P, P, U, C.POINTER(U), P)
    bind("CloseFile", B, P)
    return dll


class Archive:
    def __init__(self, path, names=True):
        self.api, self.handle = library(), P()
        if not self.api.SFileOpenArchive(_path(path), 0, 0x100, C.byref(self.handle)):
            raise ValueError("Unable to read a PC game archive.")
        if names and self.api.SFileAddListFile(self.handle, _path(ROOT / "Listfile.txt")):
            self.close()
            raise ValueError("The PC filename list is missing or invalid.")

    def close(self):
        if self.handle:
            self.api.SFileCloseArchive(self.handle)
            self.handle = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()

    def number(self):
        v = U()
        if not self.api.SFileGetFileInfo(self.handle, 36, C.byref(v), 4, None) or v.value > 20000:
            raise ValueError("Invalid PC archive count.")
        return v.value

    def entries(self):
        size = self.number()
        entry = _Found()
        handle = self.api.SFileFindFirstFile(self.handle, b"*", C.byref(entry), None)
        if not handle or handle == P(-1).value:
            raise ValueError("Cannot enumerate PC resources.")
        result = []
        try:
            while True:
                name = entry.name.decode("latin1").replace("\\", "/")
                result.append(Item(name, entry.size, entry.block, entry.locale))
                if len(result) > size:
                    raise ValueError("Excess PC archive records.")
                if not self.api.SFileFindNextFile(handle, C.byref(entry)):
                    break
        finally:
            self.api.SFileFindClose(handle)
        if len(result) != size or len({x.block for x in result}) != size:
            raise ValueError("Incomplete PC archive inventory.")
        return sorted(result, key=lambda x: x.block)

    def read(self, item, limit=96 * 1024 * 1024):
        name = item.path if isinstance(item, Item) else item
        handle = P()
        locale = self.api.SFileSetLocale(item.locale if isinstance(item, Item) else 0)
        try:
            key = name.replace("/", "\\").encode("latin1")
            if not self.api.SFileOpenFileEx(self.handle, key, 0, C.byref(handle)):
                raise KeyError(name)
            size = self.api.SFileGetFileSize(handle, None)
            if size > limit or (isinstance(item, Item) and size != item.size):
                raise ValueError("Unexpected file length for " + name)
            if isinstance(item, Item):
                block = U()
                if self.api.SFileGetFileInfo(handle, 48, C.byref(block), 4, None) and block.value != item.block:
                    raise ValueError("Wrong language or source block for " + name)
            buf, count = C.create_string_buffer(size), U()
            if size and (not self.api.SFileReadFile(handle, buf, size, C.byref(count), None)
                         or count.value != size):
                raise ValueError("Incomplete read of " + name)
            return buf.raw
        finally:
            if handle:
                self.api.SFileCloseFile(handle)
            self.api.SFileSetLocale(locale)
