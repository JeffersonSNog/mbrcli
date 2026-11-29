KVER ?= $(shell uname -r)
KDIR ?= /lib/modules/$(KVER)/build
ZIG ?= zig

.PHONY: all modulo cliente teste-zig teste carregar descarregar clean

all: modulo cliente

modulo:
	$(MAKE) -C $(KDIR) M=$(CURDIR)/kernel ZIG=$(ZIG) modules
	cp kernel/zigcalc.ko zigcalc.ko

zigcalc: client/main.zig kernel/zigcalc_abi.zig
	$(ZIG) build-exe -O ReleaseSafe --dep abi -Mroot=client/main.zig -Mabi=kernel/zigcalc_abi.zig -femit-bin=zigcalc

cliente: zigcalc

teste-zig:
	$(ZIG) test kernel/zigcalc.zig

teste: all
	sh tests/test.sh

carregar: modulo
	insmod ./zigcalc.ko

descarregar:
	rmmod zigcalc

clean:
	-$(MAKE) -C $(KDIR) M=$(CURDIR)/kernel clean
	rm -f zigcalc.ko zigcalc zigcalc.o
