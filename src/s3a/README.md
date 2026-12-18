# VT100 on the Olimex MOD-VGA (Spartan-3A XC3S200A), ISE 14.7

`./build_ise.sh` from the repository root. See the script header for the
settings (PART, UCF, CLKIN_MHZ, SEED, ISE_SETTINGS).

## Flow

XST cannot read the sources: they are VHDL-2008 (unary reduction operators
such as `and x` / `nor x`, reading `out` ports, expressions in port maps,
`hread`), and XST only takes VHDL-93 for the Spartan-3A. So synthesis is
GHDL + yosys (`synth_xilinx -family xc3s`, the iCE40 build's front end) to an
EDIF netlist, and ISE does ngdbuild, map, par, trce and bitgen. Yosys with
the ghdl plugin (OSS CAD Suite) must be on the same machine as ISE.

## Status

* Not built with ISE yet: the yosys part runs (`./build_ise.sh synth`), the
  ISE part is untested.
* Size: yosys maps the design to about 4000 4-input LUTs (with INV cells),
  the XC3S200A has 3584. It will very likely not fit; an XC3S400A (7168) or
  bigger would. Block RAM fits (13 of 16 RAMB16), and so do the clocks
  (2 DCM_SP, 5 BUFG, 3 BUFGMUX).
* `mod-vga.ucf` has no pin numbers yet (TODO_LOC). The build stops until
  they are filled in.

## Clocks (clocks_s3a.v)

| clock  | MHz    | from                         | used for                              |
|--------|--------|------------------------------|---------------------------------------|
| clk48  | 48.077 | DCM A CLKFX (25 x 25/13)     | DCM B input, scan doubler sample      |
| clk96  | 96.154 | DCM B CLK2X                  | scan doubler playback, VGA pins       |
| clk24  | 24.038 | DCM B CLKFX (x 2/4)          | clk_i, i8224, 132-column dot clock    |
| clk16  | 16.026 | DCM B CLKDV (/ 3)            | 80-column dot clock                   |

All four are phase-locked at integer ratios, as on the iCE40 build
(VIDEO_CLOCK=96, CPU_CLOCK=24). CLKIN_MHZ=50 sets DCM A to x 25/26.
