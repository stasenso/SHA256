NASM ?= nasm
PYTHON ?= python3
OBJDUMP ?= objdump
READELF ?= readelf

SOFTWARE := build/software
SHA_NI := build/sha-ni
SO_FLAGS := -shared --no-undefined -z noexecstack -z text

.PHONY: all sha-ni test test-sha-ni clean
all: $(SOFTWARE)/libsha256.so

sha-ni: $(SHA_NI)/libsha256.so

$(SHA_NI)/sha-256.o: NASM_ISA := -DSHA256_USE_SHA_NI

$(SOFTWARE)/sha-256.o $(SHA_NI)/sha-256.o: sha-256.asm
	mkdir -p $(@D)
	$(NASM) -f elf64 $(NASMFLAGS) $(NASM_ISA) -o $@ $<

$(SOFTWARE)/libsha256.so: $(SOFTWARE)/sha-256.o sha-256.map
	$(LD) $(LDFLAGS) $(SO_FLAGS) -soname libsha256.so --version-script=sha-256.map -o $@ $<

$(SHA_NI)/libsha256.so: $(SHA_NI)/sha-256.o sha-256.map
	$(LD) $(LDFLAGS) $(SO_FLAGS) -soname libsha256.so --version-script=sha-256.map -o $@ $<

build/abi.o: tests/abi.asm
	mkdir -p $(@D)
	$(NASM) -f elf64 $(NASMFLAGS) -o $@ $<

$(SOFTWARE)/libsha256-abi.so: build/abi.o $(SOFTWARE)/libsha256.so
	$(LD) $(LDFLAGS) $(SO_FLAGS) -o $@ $< -L$(@D) -lsha256 -rpath '$$ORIGIN'

$(SHA_NI)/libsha256-abi.so: build/abi.o $(SHA_NI)/libsha256.so
	$(LD) $(LDFLAGS) $(SO_FLAGS) -o $@ $< -L$(@D) -lsha256 -rpath '$$ORIGIN'

test: $(SOFTWARE)/libsha256-abi.so
	$(PYTHON) tests/test_sha256.py $(SOFTWARE) --objdump $(OBJDUMP) --readelf $(READELF)

test-sha-ni: $(SHA_NI)/libsha256-abi.so
	$(PYTHON) tests/test_sha256.py $(SHA_NI) --objdump $(OBJDUMP) --readelf $(READELF) --sha-ni

clean:
	rm -rf -- build
