/* ==============================================================================
 * MicroKernel Linker Script - Multiboot2
 * linker-mb2.ld
 * 
 * Defines memory layout for Multiboot2 boot
 * ============================================================================== */

OUTPUT_FORMAT("elf64-x86-64")
OUTPUT_ARCH(i386:x86-64)
ENTRY(multiboot_entry)

/* Kernel is loaded at 1MB */
KERNEL_PHYS_BASE = 0x100000;

SECTIONS
{
    /* Start at 1MB physical */
    . = KERNEL_PHYS_BASE;
    
    /* Multiboot2 header must be in first 32KB */
    .multiboot2 ALIGN(8) : AT(ADDR(.multiboot2))
    {
        *(.multiboot2)
    }
    
    /* Code section */
    .text ALIGN(4K) : AT(ADDR(.text))
    {
        _text_start = .;
        *(.text)
        *(.text.*)
        _text_end = .;
    }
    
    /* Read-only data */
    .rodata ALIGN(4K) : AT(ADDR(.rodata))
    {
        _rodata_start = .;
        *(.rodata)
        *(.rodata.*)
        _rodata_end = .;
    }
    
    /* Initialized data */
    .data ALIGN(4K) : AT(ADDR(.data))
    {
        _data_start = .;
        *(.data)
        *(.data.*)
        _data_end = .;
    }
    
    /* Uninitialized data */
    .bss ALIGN(4K) : AT(ADDR(.bss))
    {
        _bss_start = .;
        *(COMMON)
        *(.bss)
        *(.bss.*)
        _bss_end = .;
    }
    
    /* End of kernel */
    _kernel_end = .;
    
    /* Discard unwanted sections */
    /DISCARD/ :
    {
        *(.comment)
        *(.note.*)
        *(.eh_frame*)
    }
}
