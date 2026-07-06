# ==============================================================================
# MicroKernel Makefile
# ==============================================================================

# Tools
ASM = nasm
LD = ld
QEMU = qemu-system-x86_64
DD = dd

# Flags
ASMFLAGS = -f elf64 -I include/
ASMFLAGS_BIN = -f bin -I include/
LDFLAGS = -n -T linker.ld

# Directories
BOOT_BIOS = boot/bios
BOOT_UEFI = boot/uefi
BOOT_MB2 = boot/multiboot2
KERNEL = kernel
DRIVERS = kernel/drivers
POSIX = kernel/posix
BUILD = build

# Output files
BIOS_IMG = $(BUILD)/microkernel-bios.img
UEFI_IMG = $(BUILD)/microkernel-uefi.img
MB2_ELF = $(BUILD)/microkernel-mb2.elf
KERNEL_BIN = $(BUILD)/kernel.bin

# Source files
KERNEL_SRCS = $(KERNEL)/entry.asm \
              $(KERNEL)/gdt.asm \
              $(KERNEL)/idt.asm \
              $(KERNEL)/memory.asm \
              $(KERNEL)/scheduler.asm \
              $(KERNEL)/syscall.asm \
              $(KERNEL)/ipc.asm \
              $(KERNEL)/console.asm \
              $(KERNEL)/cpu.asm \
              $(KERNEL)/time.asm \
              $(KERNEL)/keyboard.asm \
              $(DRIVERS)/serial.asm \
              $(DRIVERS)/vga.asm \
              $(POSIX)/vfs.asm \
              $(POSIX)/signal.asm \
              $(POSIX)/process.asm \
              $(POSIX)/posix_syscall.asm

KERNEL_OBJS = $(patsubst %.asm,$(BUILD)/%.o,$(KERNEL_SRCS))

# Default target
all: dirs $(BIOS_IMG) $(MB2_ELF)

# Create build directories
dirs:
	@mkdir -p $(BUILD)/$(KERNEL)
	@mkdir -p $(BUILD)/$(DRIVERS)
	@mkdir -p $(BUILD)/$(POSIX)
	@mkdir -p $(BUILD)/$(BOOT_BIOS)
	@mkdir -p $(BUILD)/$(BOOT_UEFI)
	@mkdir -p $(BUILD)/$(BOOT_MB2)

# ==============================================================================
# BIOS Boot Image
# ==============================================================================
$(BIOS_IMG): $(BUILD)/stage1.bin $(BUILD)/stage2.bin $(KERNEL_BIN)
	@echo "Creating BIOS bootable image..."
	$(DD) if=/dev/zero of=$@ bs=512 count=2880 2>/dev/null
	$(DD) if=$(BUILD)/stage1.bin of=$@ bs=512 count=1 conv=notrunc 2>/dev/null
	$(DD) if=$(BUILD)/stage2.bin of=$@ bs=512 seek=1 conv=notrunc 2>/dev/null
	$(DD) if=$(KERNEL_BIN) of=$@ bs=512 seek=33 conv=notrunc 2>/dev/null
	@echo "BIOS image created: $@"

$(BUILD)/stage1.bin: $(BOOT_BIOS)/stage1.asm
	$(ASM) $(ASMFLAGS_BIN) -o $@ $<

$(BUILD)/stage2.bin: $(BOOT_BIOS)/stage2.asm
	$(ASM) $(ASMFLAGS_BIN) -o $@ $<

# ==============================================================================
# Kernel Binary
# ==============================================================================
$(KERNEL_BIN): $(KERNEL_OBJS) linker.ld
	@echo "Linking kernel..."
	$(LD) $(LDFLAGS) -o $(BUILD)/kernel.elf $(KERNEL_OBJS)
	objcopy -O binary $(BUILD)/kernel.elf $@
	@echo "Kernel binary created: $@"

$(BUILD)/%.o: %.asm
	@mkdir -p $(dir $@)
	$(ASM) $(ASMFLAGS) -o $@ $<

# ==============================================================================
# Multiboot2 ELF (for GRUB)
# ==============================================================================
$(MB2_ELF): $(BUILD)/$(BOOT_MB2)/header.o $(KERNEL_OBJS) linker-mb2.ld
	@echo "Creating Multiboot2 ELF..."
	$(LD) -n -T linker-mb2.ld -o $@ $(BUILD)/$(BOOT_MB2)/header.o $(KERNEL_OBJS)
	@echo "Multiboot2 ELF created: $@"

$(BUILD)/$(BOOT_MB2)/header.o: $(BOOT_MB2)/header.asm
	@mkdir -p $(dir $@)
	$(ASM) $(ASMFLAGS) -o $@ $<

# ==============================================================================
# UEFI Boot (requires additional setup)
# ==============================================================================
uefi: dirs $(BUILD)/bootx64.efi
	@echo "Creating UEFI bootable image..."
	$(DD) if=/dev/zero of=$(UEFI_IMG) bs=1M count=64 2>/dev/null
	mkfs.vfat $(UEFI_IMG)
	mmd -i $(UEFI_IMG) ::/EFI
	mmd -i $(UEFI_IMG) ::/EFI/BOOT
	mcopy -i $(UEFI_IMG) $(BUILD)/bootx64.efi ::/EFI/BOOT/BOOTX64.EFI
	mcopy -i $(UEFI_IMG) $(KERNEL_BIN) ::/kernel.bin
	@echo "UEFI image created: $(UEFI_IMG)"

$(BUILD)/bootx64.efi: $(BOOT_UEFI)/boot.asm
	@echo "Building UEFI application..."
	$(ASM) -f win64 -o $(BUILD)/boot_uefi.o $<
	$(LD) -nostdlib -znocombreloc -T uefi.ld -shared -Bsymbolic \
		-o $(BUILD)/bootx64.so $(BUILD)/boot_uefi.o
	objcopy -j .text -j .sdata -j .data -j .dynamic -j .dynsym -j .rel \
		-j .rela -j .reloc --target=efi-app-x86_64 \
		$(BUILD)/bootx64.so $@

# ==============================================================================
# Run in QEMU
# ==============================================================================
run-bios: $(BIOS_IMG)
	$(QEMU) -drive file=$(BIOS_IMG),format=raw,if=floppy \
		-serial stdio \
		-m 128M \
		-no-reboot \
		-no-shutdown

run-bios-debug: $(BIOS_IMG)
	$(QEMU) -drive file=$(BIOS_IMG),format=raw,if=floppy \
		-serial stdio \
		-m 128M \
		-no-reboot \
		-no-shutdown \
		-S -s &
	@echo "QEMU started. Connect with: gdb -ex 'target remote localhost:1234'"

run-uefi: $(UEFI_IMG)
	$(QEMU) -drive file=$(UEFI_IMG),format=raw \
		-bios /usr/share/ovmf/OVMF.fd \
		-serial stdio \
		-m 128M \
		-no-reboot

run-grub: $(MB2_ELF)
	@echo "To test with GRUB, create an ISO with grub-mkrescue"
	@echo "Example grub.cfg:"
	@echo "  menuentry 'MicroKernel' {"
	@echo "    multiboot2 /boot/microkernel-mb2.elf"
	@echo "  }"

# Create bootable ISO with GRUB
iso: $(MB2_ELF)
	@mkdir -p $(BUILD)/iso/boot/grub
	cp $(MB2_ELF) $(BUILD)/iso/boot/
	echo 'menuentry "MicroKernel" {' > $(BUILD)/iso/boot/grub/grub.cfg
	echo '  multiboot2 /boot/microkernel-mb2.elf' >> $(BUILD)/iso/boot/grub/grub.cfg
	echo '}' >> $(BUILD)/iso/boot/grub/grub.cfg
	grub-mkrescue -o $(BUILD)/microkernel.iso $(BUILD)/iso 2>/dev/null || \
		echo "grub-mkrescue not found, skipping ISO creation"

run-iso: iso
	$(QEMU) -cdrom $(BUILD)/microkernel.iso \
		-serial stdio \
		-m 128M \
		-no-reboot

# ==============================================================================
# Clean
# ==============================================================================
clean:
	rm -rf $(BUILD)

# ==============================================================================
# Help
# ==============================================================================
help:
	@echo "MicroKernel Build System"
	@echo ""
	@echo "Targets:"
	@echo "  all        - Build BIOS and Multiboot2 images (default)"
	@echo "  bios       - Build BIOS bootable floppy image"
	@echo "  uefi       - Build UEFI bootable image"
	@echo "  iso        - Build GRUB bootable ISO"
	@echo "  run-bios   - Run BIOS image in QEMU"
	@echo "  run-uefi   - Run UEFI image in QEMU (requires OVMF)"
	@echo "  run-iso    - Run ISO in QEMU"
	@echo "  clean      - Remove build artifacts"
	@echo "  help       - Show this help"

.PHONY: all dirs clean help run-bios run-bios-debug run-uefi run-grub iso run-iso uefi
