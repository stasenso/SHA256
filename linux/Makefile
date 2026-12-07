NASM ?= nasm
PYTHON ?= python3
OBJDUMP ?= objdump
READELF ?= readelf

LINUX_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
BUILD := $(LINUX_DIR)build
SOFTWARE := $(BUILD)/software
SHA_NI := $(BUILD)/sha-ni
EXPORTS := $(LINUX_DIR)sha-256.map
VECTORS := $(LINUX_DIR)../tests/sha256-vectors.txt
SO_FLAGS := -shared --no-undefined -z noexecstack -z text

.PHONY: all sha-ni test test-sha-ni clean
all: $(SOFTWARE)/libsha256.so

sha-ni: $(SHA_NI)/libsha256.so

$(SHA_NI)/sha-256.o: NASM_ISA := -DSHA256_USE_SHA_NI

$(SOFTWARE)/sha-256.o $(SHA_NI)/sha-256.o: $(LINUX_DIR)sha-256.asm
	mkdir -p $(@D)
	$(NASM) -f elf64 $(NASMFLAGS) $(NASM_ISA) -o $@ $<

$(SOFTWARE)/libsha256.so $(SHA_NI)/libsha256.so: %/libsha256.so: %/sha-256.o $(EXPORTS)
	$(LD) $(LDFLAGS) $(SO_FLAGS) -soname libsha256.so --version-script=$(EXPORTS) -o $@ $<

$(BUILD)/abi.o: $(LINUX_DIR)tests/abi.asm
	mkdir -p $(@D)
	$(NASM) -f elf64 $(NASMFLAGS) -o $@ $<

$(SOFTWARE)/libsha256-abi.so $(SHA_NI)/libsha256-abi.so: %/libsha256-abi.so: $(BUILD)/abi.o %/libsha256.so
	$(LD) $(LDFLAGS) $(SO_FLAGS) -o $@ $< -L$(@D) -lsha256 -rpath '$$ORIGIN'

test: $(SOFTWARE)/libsha256-abi.so
	$(PYTHON) $(LINUX_DIR)tests/test_sha256.py $(SOFTWARE) $(VECTORS) --objdump $(OBJDUMP) --readelf $(READELF)

test-sha-ni: $(SHA_NI)/libsha256-abi.so
	$(PYTHON) $(LINUX_DIR)tests/test_sha256.py $(SHA_NI) $(VECTORS) --objdump $(OBJDUMP) --readelf $(READELF) --sha-ni

clean:
	rm -rf -- $(BUILD)
