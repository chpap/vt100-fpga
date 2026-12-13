# nextpnr-ice40 --pre-pack script: clock constraints for the iCE40 build.
# nextpnr does not work out PLL output frequencies, so each clock is named
# here (MHz). Clocks not listed get the --freq target (25 MHz).
# VIDEO_CLOCK and CPU_CLOCK (set by Makefile.ice40) select the PLL frequencies.
import os
if os.environ.get("VIDEO_CLOCK", "96") == "96":
    video = (96.25, 48.125, 24.0625, 16.0417)
else:
    video = (100.0, 50.0, 25.0, 16.6667)
for net, mhz in (
    ("clk100", 100.0),
    ("clk96", video[0]),  # scan doubler playback
    ("clk48", video[1]),  # scan doubler sample, dot clock divider
    ("clk25", 24.0625 if os.environ.get("CPU_CLOCK", "24") == "24" else 25.0),
                          # system clock and i8224 clock (CPU_CLOCK)
    ("clk24", video[2]),  # DC011 132-column dot clock
    ("clk16", video[3]),  # DC011 80-column dot clock
):
    if net in ctx.nets:
        ctx.addClock(net, mhz)
    else:
        print("clocks.py: no net named " + net)
