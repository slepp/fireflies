PROJ    = fireflies
DEVICE  = hx1k
PACKAGE = tq144

all: $(PROJ).bin

$(PROJ).json: $(PROJ).v
	yosys -p "synth_ice40 -top fireflies -json $@" $<

$(PROJ).asc: $(PROJ).json icestick.pcf
	nextpnr-ice40 --$(DEVICE) --package $(PACKAGE) --pcf icestick.pcf --json $< --asc $@ --freq 12

$(PROJ).bin: $(PROJ).asc
	icepack $< $@

timing: $(PROJ).asc
	icetime -d $(DEVICE) -mtr $(PROJ).rpt $<

prog: $(PROJ).bin
	iceprog $<

clean:
	rm -f $(PROJ).json $(PROJ).asc $(PROJ).bin $(PROJ).rpt

.PHONY: all timing prog clean
