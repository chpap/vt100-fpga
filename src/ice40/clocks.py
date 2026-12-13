# nextpnr-ice40 --pre-pack script: clock constraints for the iCE40 build.
# Each clock is named here (MHz), under the first of its net names that the
# netlist has. Clocks not listed get the --freq target (25 MHz).
for names, mhz in (
    (("clk100",), 100.0),
    (("clocks_inst.clk96", "clk96"), 96.25),   # 80-column dot clock divider
    (("clk25",), 25.0),                        # system clock and i8224 clock
    (("dot132",), 48.125),                     # DC011 132-column dot clock (2 x VT100)
    (("dot80", "clocks_inst.div3_q"), 32.0833), # DC011 80-column dot clock (2 x VT100)
):
    net = next((n for n in names if n in ctx.nets), None)
    if net is not None:
        ctx.addClock(net, mhz)
    else:
        print("clocks.py: no net named " + " or ".join(names))
