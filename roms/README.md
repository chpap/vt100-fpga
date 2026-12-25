# ROM images

One hex byte per line, read during synthesis.

| File | Contents |
| --- | --- |
| `vt100.rom.hex` | VT100 firmware, 8K at 0000-1FFF (23-061E2, 23-032E2, 23-033E2, 23-034E2) |
| `vt100.rom.nomemtest.hex` | The same without the memory test, not in the build |
| `avo.rom.hex` | AVO program ROM, 8K at 8000-9FFF, zeros |
| `character_rom.hex` | Character generator (23-018E2) |
| `invaders.rom.hex` | VT100 firmware with the calls into the Invaders game, 8K at 0000-1FFF |
| `invaders.avo.rom.hex` | The Invaders game, 8K at 8000-9FFF (AVO program ROM) |

## Invaders

`ROMS=invaders` builds the Nexys A7 with the two `invaders` files instead of
`vt100.rom.hex` and `avo.rom.hex`. Everything else in the terminal stays the same.

To play: SET-UP (F5 on the PS/2 keyboard), then `i`. RETURN starts a game, the left and
right arrows move, the space bar fires and SET-UP leaves the game.

The images were assembled from
https://github.com/LegalizeAdulthood/vt100-firmware, commit
`56dcc6a6e71556a0e47fafa257d8f1327d0fe079`. The two files must come from the same build,
because they call each other at fixed addresses. To make them again, build the target
`invaders-rom` there (see its ReadMe) and convert `invaders.bin` and `invaders-avo.bin`:

    hexdump -v -e '1/1 "  %02x\n"' invaders.bin > invaders.rom.hex
    hexdump -v -e '1/1 "  %02x\n"' invaders-avo.bin > invaders.avo.rom.hex
