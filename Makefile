PROJ    ?= fireflies
DEVICE  = hx1k
PACKAGE = tq144

all: $(PROJ).bin

$(PROJ).json: $(PROJ).v
	yosys -p "synth_ice40 -top $(PROJ) -json $@" $<

$(PROJ).asc: $(PROJ).json icestick.pcf
	nextpnr-ice40 --$(DEVICE) --package $(PACKAGE) --pcf icestick.pcf --json $< --asc $@ --freq 12

$(PROJ).bin: $(PROJ).asc
	icepack $< $@

timing: $(PROJ).asc
	icetime -d $(DEVICE) -mtr $(PROJ).rpt $<

prog: $(PROJ).bin
	iceprog $<

clean:
	rm -f fireflies.json fireflies.asc fireflies.bin fireflies.rpt \
	      musicbox.json musicbox.asc musicbox.bin musicbox.rpt

.PHONY: all timing prog clean
