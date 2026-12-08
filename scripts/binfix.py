"""Teach cdtb 1.3.0 the bin field types League added after patch 16.1 (first seen in Kog'Maw's 16.23 skin0.bin).

Type 0xB5 is a list with a u32 hash in front of it (StaticMaterialDef.samplerValues uses it). We read it as a
plain LIST so the rest of the tooling sees the same shape older bins have. Import this before reading bins:

    import binfix  # noqa: F401
"""
import os
import pathlib

os.environ.setdefault("CDTB_HASHES_DIR", str(pathlib.Path(__file__).resolve().parents[2] / "tools" / "cdtb" / "hashes" / "lol"))

from cdtb import binfile as _B  # noqa: E402

HASHED_LIST = 0xB5
HASH_PLUS_BYTE = 0x4D   # first seen in Akali's 16.23 skin bins: a u32 hash and one byte (read as the hash)

if not getattr(_B.BinReader, "_isaacleague_binfix", False):
    _parse = _B.BinReader.parse_bintype

    def _read_typed(self, raw):
        if raw == HASHED_LIST:
            self.read_fmt("<L")
            return _B.BinType.LIST, self.read_list()
        if raw == HASH_PLUS_BYTE:
            h, _ = self.read_fmt("<LB")
            return _B.BinType.HASH, _B.BinHashValue(h) if hasattr(_B, "BinHashValue") else h
        t = _parse(self, raw)
        return t, self.read_bvalue(t)

    def read_field(self):
        hname, raw = self.read_fmt("<LB")
        t, v = _read_typed(self, raw)
        return _B.BinField(hname, t, v)

    def read_list(self):
        raw, _, count = self.read_fmt("<BLL")
        if raw in (HASHED_LIST, HASH_PLUS_BYTE):
            return _B.BinList(_B.BinType.LIST if raw == HASHED_LIST else _B.BinType.HASH, [_read_typed(self, raw)[1] for _ in range(count)])
        vtype = _parse(self, raw)
        return _B.BinList(vtype, [self.read_bvalue(vtype) for _ in range(count)])

    _B.BinReader.read_field = read_field
    _B.BinReader.read_list = read_list
    _B.BinReader._vtype_to_bvalue_reader[_B.BinType.LIST] = read_list
    _B.BinReader._vtype_to_bvalue_reader[_B.BinType.LIST2] = read_list
    _B.BinReader._isaacleague_binfix = True
