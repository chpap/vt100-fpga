# nextpnr-ice40 --pre-pack script: clock constraints for the iCE40 build.
# nextpnr does not work out PLL output frequencies, so each clock is named
# here (MHz). Clocks not listed get the --freq target (25 MHz).
for net, mhz in (
    ("clk100", 100.0),
    ("clk96", 96.25),    # scan doubler playback
    ("clk48", 48.125),   # scan doubler sample, dot clock divider
    ("clk25", 25.0),     # system clock and i8224 clock
    ("clk24", 24.0625),  # DC011 132-column dot clock
    ("clk16", 16.0417),  # DC011 80-column dot clock
):
    if net in ctx.nets:
        ctx.addClock(net, mhz)
    else:
        print("clocks.py: no net named " + net)
