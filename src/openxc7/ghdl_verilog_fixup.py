#!/usr/bin/env python3
"""Make GHDL's Verilog output (ghdl synth --out=verilog) readable by yosys.

  - Removes the $fatal(...) calls GHDL emits for failed assertions, which
    yosys does not accept.
  - Splits very long sized literals into a concatenation of 1024-bit pieces.
    GHDL writes a ROM's initial value as one literal (65536'b... for the 8 KB
    boot and font ROMs); yosys' Verilog lexer stops with "input buffer
    overflow, can't enlarge buffer because scanner uses REJECT" on a token
    that long.

Usage: ghdl_verilog_fixup.py <in.v> <out.v>
"""
import re
import sys

CHUNK = 1024  # bits per piece
LITERAL = re.compile(r"(\d+)'([bB])([01xXzZ_]+)")
FATAL = re.compile(r"\$fatal[^)]*\)")


def split_literal(match):
    width = int(match.group(1))
    bits = match.group(3).replace("_", "")
    if len(bits) <= CHUNK or len(bits) != width:
        return match.group(0)
    pieces = []
    first = width % CHUNK
    pos = 0
    if first:
        pieces.append("%d'b%s" % (first, bits[:first]))
        pos = first
    while pos < width:
        pieces.append("%d'b%s" % (CHUNK, bits[pos:pos + CHUNK]))
        pos += CHUNK
    return "{" + ",\n    ".join(pieces) + "}"


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    with open(sys.argv[1]) as f:
        text = f.read()
    text = FATAL.sub("", text)
    text = LITERAL.sub(split_literal, text)
    with open(sys.argv[2], "w") as f:
        f.write(text)


if __name__ == "__main__":
    main()
