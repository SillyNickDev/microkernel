; ==============================================================================
; MicroKernel - Multiboot2 Header and Entry
; boot/multiboot2/header.asm
;
; Multiboot2 specification compliant header for GRUB2 boot
; ==============================================================================

[BITS 32]

%include "include/macros.inc"

; ==============================================================================
; Multiboot2 Constants
; ==============================================================================
MULTIBOOT2_MAGIC            equ 0xE85250D6
MULTIBOOT2_ARCH_I386        equ 0
MULTIBOOT2_HEADER_LENGTH    equ multiboot_header_end - multiboot_header_start

; Tag types
MULTIBOOT2_TAG_END              equ 0
MULTIBOOT2_TAG_INFO_REQUEST     equ 1
MULTIBOOT2_TAG_ADDRESS          equ 2
MULTIBOOT2_TAG_ENTRY_ADDRESS    equ 3
MULTIBOOT2_TAG_FLAGS            equ 4
MULTIBOOT2_TAG_FRAMEBUFFER      equ 5
MULTIBOOT2_TAG_MODULE_ALIGN     equ 6
MULTIBOOT2_TAG_EFI_BS           equ 7
MULTIBOOT2_TAG_ENTRY_ADDRESS_EFI32  equ 8
MULTIBOOT2_TAG_ENTRY_ADDRESS_EFI64  equ 9
MULTIBOOT2_TAG_RELOCATABLE      equ 10

; Boot info tag types
MULTIBOOT2_TAG_TYPE_END             equ 0
MULTIBOOT2_TAG_TYPE_CMDLINE         equ 1
MULTIBOOT2_TAG_TYPE_BOOT_LOADER_NAME equ 2
MULTIBOOT2_TAG_TYPE_MODULE          equ 3
MULTIBOOT2_TAG_TYPE_BASIC_MEMINFO   equ 4
MULTIBOOT2_TAG_TYPE_BOOTDEV         equ 5
MULTIBOOT2_TAG_TYPE_MMAP            equ 6
MULTIBOOT2_TAG_TYPE_VBE             equ 7
MULTIBOOT2_TAG_TYPE_FRAMEBUFFER     equ 8
MULTIBOOT2_TAG_TYPE_ELF_SECTIONS    equ 9
MULTIBOOT2_TAG_TYPE_APM             equ 10
MULTIBOOT2_TAG_TYPE_EFI32           equ 11
MULTIBOOT2_TAG_TYPE_EFI64           equ 12
MULTIBOOT2_TAG_TYPE_SMBIOS          equ 13
MULTIBOOT2_TAG_TYPE_ACPI_OLD        equ 14
MULTIBOOT2_TAG_TYPE_ACPI_NEW        equ 15
MULTIBOOT2_TAG_TYPE_NETWORK         equ 16
MULTIBOOT2_TAG_TYPE_EFI_MMAP        equ 17
MULTIBOOT2_TAG_TYPE_EFI_BS          equ 18

; Multiboot2 bootloader magic (passed in EAX)
MULTIBOOT2_BOOTLOADER_MAGIC     equ 0x36D76289

; ==============================================================================
; Multiboot2 Header (must be in first 32KB of kernel image)
; ==============================================================================
section .multiboot2 alloc
align 8
multiboot_header_start:
    dd MULTIBOOT2_MAGIC                 ; Magic number
    dd MULTIBOOT2_ARCH_I386             ; Architecture (i386)
    dd MULTIBOOT2_HEADER_LENGTH         ; Header length
    dd -(MULTIBOOT2_MAGIC + MULTIBOOT2_ARCH_I386 + MULTIBOOT2_HEADER_LENGTH)  ; Checksum

    ; === Information Request Tag ===
    align 8
    info_request_tag_start:
        dw MULTIBOOT2_TAG_INFO_REQUEST      ; Type
        dw 0                                 ; Flags (optional)
        dd info_request_tag_end - info_request_tag_start  ; Size
        ; Requested tags
        dd MULTIBOOT2_TAG_TYPE_CMDLINE
        dd MULTIBOOT2_TAG_TYPE_BOOT_LOADER_NAME
        dd MULTIBOOT2_TAG_TYPE_BASIC_MEMINFO
        dd MULTIBOOT2_TAG_TYPE_MMAP
        dd MULTIBOOT2_TAG_TYPE_FRAMEBUFFER
        dd MULTIBOOT2_TAG_TYPE_ACPI_OLD
        dd MULTIBOOT2_TAG_TYPE_ACPI_NEW
    info_request_tag_end:

    ; === Address Tag (optional - for non-ELF loading) ===
    align 8
    address_tag_start:
        dw MULTIBOOT2_TAG_ADDRESS           ; Type
        dw 0                                 ; Flags (optional)
        dd address_tag_end - address_tag_start  ; Size
        dd multiboot_header_start           ; Header address
        dd _start                           ; Load address start
        dd _data_end                        ; Load address end (0 = load all)
        dd _bss_end                         ; BSS end address
    address_tag_end:

    ; === Entry Address Tag ===
    align 8
    entry_tag_start:
        dw MULTIBOOT2_TAG_ENTRY_ADDRESS     ; Type
        dw 0                                 ; Flags (optional)
        dd entry_tag_end - entry_tag_start  ; Size
        dd multiboot_entry                  ; Entry point address
    entry_tag_end:

    ; === Framebuffer Tag (request graphics mode) ===
    align 8
    framebuffer_tag_start:
        dw MULTIBOOT2_TAG_FRAMEBUFFER       ; Type
        dw 0                                 ; Flags (optional)
        dd framebuffer_tag_end - framebuffer_tag_start  ; Size
        dd 1024                             ; Width
        dd 768                              ; Height
        dd 32                               ; Depth (bits per pixel)
    framebuffer_tag_end:

    ; === Module Alignment Tag ===
    align 8
    module_align_tag_start:
        dw MULTIBOOT2_TAG_MODULE_ALIGN      ; Type
        dw 0                                 ; Flags
        dd module_align_tag_end - module_align_tag_start  ; Size
    module_align_tag_end:

    ; === End Tag ===
    align 8
    end_tag_start:
        dw MULTIBOOT2_TAG_END               ; Type
        dw 0                                 ; Flags
        dd 8                                ; Size
    end_tag_end:

multiboot_header_end:

; ==============================================================================
; Entry Point (32-bit Protected Mode from GRUB)
; EAX = Multiboot2 bootloader magic
; EBX = Physical address of multiboot2 info structure
; ==============================================================================
section .text
global _start
global multiboot_entry

_start:
multiboot_entry:
    ; Disable interrupts
    cli

    ; Save multiboot info
    mov [multiboot_magic], eax
    mov [multiboot_info], ebx

    ; Verify multiboot magic
    cmp eax, MULTIBOOT2_BOOTLOADER_MAGIC
    jne .not_multiboot

    ; Set up stack
    mov esp, stack_top

    ; Parse multiboot info structure
    call parse_multiboot_info

    ; Set up page tables for long mode
    call setup_page_tables_32

    ; Enable PAE
    mov eax, cr4
    or eax, CR4_PAE
    mov cr4, eax

    ; Load page table
    mov eax, pml4_table
    mov cr3, eax

    ; Enable long mode in EFER
    mov ecx, MSR_EFER
    rdmsr
    or eax, EFER_LME
    wrmsr

    ; Enable paging
    mov eax, cr0
    or eax, CR0_PG
    mov cr0, eax

    ; Load 64-bit GDT
    lgdt [gdt64_ptr]

    ; Jump to 64-bit code
    jmp 0x08:long_mode_entry

.not_multiboot:
    ; Not booted by multiboot2 compliant loader
    mov esi, not_multiboot_msg
    call print_string_32
    jmp halt_32

; ==============================================================================
; Parse Multiboot2 Information Structure
; ==============================================================================
parse_multiboot_info:
    push ebx
    push esi
    push edi

    mov esi, [multiboot_info]
    
    ; First 8 bytes: total_size and reserved
    mov eax, [esi]                  ; Total size
    mov [multiboot_total_size], eax
    add esi, 8                      ; Skip header

.parse_loop:
    ; Check if we've reached the end
    mov eax, esi
    sub eax, [multiboot_info]
    cmp eax, [multiboot_total_size]
    jge .parse_done

    ; Read tag type and size
    mov eax, [esi]                  ; Type
    mov ecx, [esi + 4]              ; Size

    ; Check for end tag
    cmp eax, MULTIBOOT2_TAG_TYPE_END
    je .parse_done

    ; Process tag based on type
    cmp eax, MULTIBOOT2_TAG_TYPE_CMDLINE
    je .tag_cmdline

    cmp eax, MULTIBOOT2_TAG_TYPE_MMAP
    je .tag_mmap

    cmp eax, MULTIBOOT2_TAG_TYPE_FRAMEBUFFER
    je .tag_framebuffer

    cmp eax, MULTIBOOT2_TAG_TYPE_ACPI_OLD
    je .tag_acpi_old

    cmp eax, MULTIBOOT2_TAG_TYPE_BASIC_MEMINFO
    je .tag_meminfo

    jmp .next_tag

.tag_cmdline:
    lea eax, [esi + 8]              ; Command line string
    mov [cmdline_ptr], eax
    jmp .next_tag

.tag_mmap:
    mov eax, [esi + 8]              ; Entry size
    mov [mmap_entry_size], eax
    mov eax, [esi + 12]             ; Entry version
    mov [mmap_entry_version], eax
    lea eax, [esi + 16]             ; First entry
    mov [mmap_ptr], eax
    ; Calculate number of entries
    mov eax, ecx
    sub eax, 16                     ; Subtract header
    xor edx, edx
    mov ebx, [mmap_entry_size]
    div ebx
    mov [mmap_count], eax
    jmp .next_tag

.tag_framebuffer:
    mov eax, [esi + 8]              ; Address (low)
    mov [framebuffer_addr], eax
    mov eax, [esi + 12]             ; Address (high)
    mov [framebuffer_addr + 4], eax
    mov eax, [esi + 16]             ; Pitch
    mov [framebuffer_pitch], eax
    mov eax, [esi + 20]             ; Width
    mov [framebuffer_width], eax
    mov eax, [esi + 24]             ; Height
    mov [framebuffer_height], eax
    mov al, [esi + 28]              ; BPP
    mov [framebuffer_bpp], al
    mov al, [esi + 29]              ; Type
    mov [framebuffer_type], al
    jmp .next_tag

.tag_acpi_old:
    lea eax, [esi + 8]              ; RSDP
    mov [acpi_rsdp], eax
    jmp .next_tag

.tag_meminfo:
    mov eax, [esi + 8]              ; mem_lower (KB)
    mov [mem_lower], eax
    mov eax, [esi + 12]             ; mem_upper (KB)
    mov [mem_upper], eax
    jmp .next_tag

.next_tag:
    ; Align to 8-byte boundary
    add ecx, 7
    and ecx, ~7
    add esi, ecx
    jmp .parse_loop

.parse_done:
    pop edi
    pop esi
    pop ebx
    ret

; ==============================================================================
; Setup Page Tables (32-bit)
; ==============================================================================
setup_page_tables_32:
    ; Clear page tables
    mov edi, pml4_table
    mov ecx, 4096 * 4 / 4           ; 4 tables
    xor eax, eax
    rep stosd

    ; PML4[0] -> PDPT
    mov eax, pdpt_table
    or eax, PTE_PRESENT | PTE_WRITABLE
    mov dword [pml4_table], eax

    ; PML4[511] -> PDPT (higher half)
    mov eax, pdpt_table
    or eax, PTE_PRESENT | PTE_WRITABLE
    mov dword [pml4_table + 511 * 8], eax

    ; PDPT[0] -> PD
    mov eax, pd_table
    or eax, PTE_PRESENT | PTE_WRITABLE
    mov dword [pdpt_table], eax

    ; PDPT[510] -> PD (for higher half kernel)
    mov eax, pd_table
    or eax, PTE_PRESENT | PTE_WRITABLE
    mov dword [pdpt_table + 510 * 8], eax

    ; PD: Identity map first 8MB using 2MB pages
    mov eax, 0x00000000
    or eax, PTE_PRESENT | PTE_WRITABLE | PTE_HUGE
    mov dword [pd_table + 0], eax
    mov eax, 0x00200000
    or eax, PTE_PRESENT | PTE_WRITABLE | PTE_HUGE
    mov dword [pd_table + 8], eax
    mov eax, 0x00400000
    or eax, PTE_PRESENT | PTE_WRITABLE | PTE_HUGE
    mov dword [pd_table + 16], eax
    mov eax, 0x00600000
    or eax, PTE_PRESENT | PTE_WRITABLE | PTE_HUGE
    mov dword [pd_table + 24], eax

    ret

; ==============================================================================
; Print String (32-bit, VGA)
; ==============================================================================
print_string_32:
    push eax
    push edi
    mov edi, 0xB8000
.loop:
    lodsb
    test al, al
    jz .done
    mov ah, 0x0F
    stosw
    jmp .loop
.done:
    pop edi
    pop eax
    ret

halt_32:
    cli
    hlt
    jmp halt_32

; ==============================================================================
; 64-bit Long Mode Code
; ==============================================================================
[BITS 64]

long_mode_entry:
    ; Reload segment registers
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; Set up 64-bit stack
    mov rsp, stack_top

    ; Clear screen
    mov edi, 0xB8000
    mov rax, 0x0F200F200F200F20
    mov ecx, 500
    rep stosq

    ; Print message
    mov edi, 0xB8000
    mov rsi, long_mode_msg
    call print_string_64

    ; Prepare arguments for kernel
    ; RDI = pointer to our boot info structure
    lea rdi, [boot_info]
    
    ; Fill boot info structure
    mov rax, [multiboot_info]
    mov [boot_info.multiboot_info], rax
    mov eax, [mmap_ptr]
    mov [boot_info.mmap_addr], rax
    mov eax, [mmap_count]
    mov [boot_info.mmap_count], eax
    mov eax, [mmap_entry_size]
    mov [boot_info.mmap_entry_size], eax
    mov rax, [framebuffer_addr]
    mov [boot_info.framebuffer_addr], rax
    mov eax, [framebuffer_width]
    mov [boot_info.framebuffer_width], eax
    mov eax, [framebuffer_height]
    mov [boot_info.framebuffer_height], eax
    mov eax, [framebuffer_pitch]
    mov [boot_info.framebuffer_pitch], eax
    mov al, [framebuffer_bpp]
    mov [boot_info.framebuffer_bpp], al

    ; Jump to kernel
    mov rax, KERNEL_PHYS_BASE
    call rax

    ; Should never reach here
    jmp halt_64

print_string_64:
    push rax
.loop:
    lodsb
    test al, al
    jz .done
    mov ah, 0x0F
    stosw
    jmp .loop
.done:
    pop rax
    ret

halt_64:
    cli
    hlt
    jmp halt_64

; ==============================================================================
; Data Section
; ==============================================================================
section .data

; Multiboot data
multiboot_magic:        dd 0
multiboot_info:         dd 0
multiboot_total_size:   dd 0

; Parsed information
cmdline_ptr:            dd 0
mmap_ptr:               dd 0
mmap_count:             dd 0
mmap_entry_size:        dd 0
mmap_entry_version:     dd 0
acpi_rsdp:              dd 0
mem_lower:              dd 0
mem_upper:              dd 0

; Framebuffer info
framebuffer_addr:       dq 0
framebuffer_pitch:      dd 0
framebuffer_width:      dd 0
framebuffer_height:     dd 0
framebuffer_bpp:        db 0
framebuffer_type:       db 0

; Messages
not_multiboot_msg:      db "Not loaded by Multiboot2 loader!", 0
long_mode_msg:          db "Multiboot2: Long Mode - Starting kernel...", 0

; Boot info structure to pass to kernel
align 8
boot_info:
    .multiboot_info:    dq 0
    .mmap_addr:         dq 0
    .mmap_count:        dd 0
    .mmap_entry_size:   dd 0
    .framebuffer_addr:  dq 0
    .framebuffer_width: dd 0
    .framebuffer_height: dd 0
    .framebuffer_pitch: dd 0
    .framebuffer_bpp:   db 0
    align 8
boot_info_end:

; 64-bit GDT
align 16
gdt64:
    dq 0                            ; Null
    ; Code segment
    dw 0                            ; Limit
    dw 0                            ; Base low
    db 0                            ; Base middle
    db 10011010b                    ; Access
    db 00100000b                    ; Flags (long mode)
    db 0                            ; Base high
    ; Data segment
    dw 0
    dw 0
    db 0
    db 10010010b
    db 0
    db 0
gdt64_end:

gdt64_ptr:
    dw gdt64_end - gdt64 - 1
    dq gdt64

; ==============================================================================
; BSS Section
; ==============================================================================
section .bss

; Page tables (4KB aligned)
align 4096
pml4_table:     resb 4096
pdpt_table:     resb 4096
pd_table:       resb 4096
pt_table:       resb 4096

; Stack
align 16
stack_bottom:
    resb 16384                      ; 16KB stack
stack_top:

; Markers for address tag
_data_end equ $
_bss_end equ $
