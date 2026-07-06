; ==============================================================================
; MicroKernel - BIOS Stage 2 Bootloader
; boot/bios/stage2.asm
;
; Stage 2 responsibilities:
; 1. Enable A20 line
; 2. Get memory map from BIOS
; 3. Load kernel from disk
; 4. Set up GDT and page tables
; 5. Switch to protected mode, then long mode
; 6. Jump to kernel
; ==============================================================================

[BITS 16]
[ORG 0x7E00]

%include "include/macros.inc"

; ==============================================================================
; Constants
; ==============================================================================
KERNEL_LOAD_ADDR    equ 0x100000    ; 1MB - kernel load address
KERNEL_START_LBA    equ 33          ; Kernel starts after bootloader
KERNEL_SECTORS      equ 128         ; Load 128 sectors (64KB initially)

; Temporary buffer for loading kernel (below 1MB, then copy to 1MB+)
TEMP_BUFFER         equ 0x10000     ; 64KB temporary buffer

; Page table locations
PML4_ADDR           equ 0x1000
PDPT_ADDR           equ 0x2000
PD_ADDR             equ 0x3000
PT_ADDR             equ 0x4000

; ==============================================================================
; Entry Point (from Stage 1)
; ==============================================================================
stage2_start:
    ; Save boot drive
    mov [boot_drive], dl

    ; Print stage2 message
    mov si, msg_stage2
    call print_string

    ; Enable A20 line
    call enable_a20
    jc .a20_error

    mov si, msg_a20
    call print_string

    ; Get memory map from BIOS
    call get_memory_map

    mov si, msg_mmap
    call print_string

    ; Load kernel to temporary buffer, then we'll copy it
    call load_kernel
    jc .load_error

    mov si, msg_kernel
    call print_string

    ; Switch to protected mode
    cli
    lgdt [gdt32_descriptor]

    mov eax, cr0
    or eax, CR0_PE
    mov cr0, eax

    jmp 0x08:protected_mode_entry

.a20_error:
    mov si, msg_a20_err
    call print_string
    jmp halt16

.load_error:
    mov si, msg_load_err
    call print_string
    jmp halt16

; ==============================================================================
; Enable A20 Line
; ==============================================================================
enable_a20:
    ; Try BIOS method first
    mov ax, 0x2401
    int 0x15
    jnc .done

    ; Try keyboard controller method
    call .wait_kbd
    mov al, 0xAD        ; Disable keyboard
    out 0x64, al

    call .wait_kbd
    mov al, 0xD0        ; Read output port
    out 0x64, al

    call .wait_kbd_data
    in al, 0x60
    push ax

    call .wait_kbd
    mov al, 0xD1        ; Write output port
    out 0x64, al

    call .wait_kbd
    pop ax
    or al, 2            ; Set A20 bit
    out 0x60, al

    call .wait_kbd
    mov al, 0xAE        ; Enable keyboard
    out 0x64, al

    call .wait_kbd

.done:
    ; Verify A20 is enabled
    call .check_a20
    ret

.wait_kbd:
    in al, 0x64
    test al, 2
    jnz .wait_kbd
    ret

.wait_kbd_data:
    in al, 0x64
    test al, 1
    jz .wait_kbd_data
    ret

.check_a20:
    pushf
    push ds
    push es
    push di
    push si

    xor ax, ax
    mov es, ax
    mov di, 0x0500

    mov ax, 0xFFFF
    mov ds, ax
    mov si, 0x0510

    mov al, [es:di]
    push ax
    mov al, [ds:si]
    push ax

    mov byte [es:di], 0x00
    mov byte [ds:si], 0xFF

    cmp byte [es:di], 0xFF

    pop ax
    mov [ds:si], al
    pop ax
    mov [es:di], al

    pop si
    pop di
    pop es
    pop ds
    popf

    je .a20_off
    clc                 ; A20 enabled
    ret
.a20_off:
    stc                 ; A20 not enabled
    ret

; ==============================================================================
; Get Memory Map using INT 15h E820
; ==============================================================================
get_memory_map:
    mov di, memory_map
    xor ebx, ebx
    xor bp, bp          ; Entry count

.loop:
    mov eax, 0xE820
    mov ecx, 24         ; Size of entry
    mov edx, 0x534D4150 ; "SMAP" signature
    int 0x15

    jc .done            ; Carry set = end or error

    cmp eax, 0x534D4150 ; Verify signature
    jne .done

    inc bp
    add di, 24

    test ebx, ebx       ; EBX = 0 means last entry
    jz .done

    cmp bp, 32          ; Max entries
    jl .loop

.done:
    mov [memory_map_count], bp
    ret

; ==============================================================================
; Load Kernel from Disk
; ==============================================================================
load_kernel:
    ; We need to load in chunks because we can only access below 1MB in real mode
    ; Then switch to unreal mode or protected mode to copy higher

    ; Enable unreal mode for high memory access
    push ds
    lgdt [gdt32_descriptor]

    mov eax, cr0
    or al, 1
    mov cr0, eax

    mov bx, 0x10        ; Data segment
    mov ds, bx

    and al, 0xFE
    mov cr0, eax
    pop ds

    ; Now we can access memory above 1MB using 32-bit addresses

    ; Load kernel using LBA
    mov word [dap_sectors], KERNEL_SECTORS
    mov word [dap_offset], TEMP_BUFFER & 0xFFFF
    mov word [dap_segment], (TEMP_BUFFER >> 4) & 0xF000
    mov dword [dap_lba_low], KERNEL_START_LBA
    mov dword [dap_lba_high], 0

    mov si, disk_packet
    mov ah, 0x42
    mov dl, [boot_drive]
    int 0x13
    jc .error

    ; Copy from temp buffer to 1MB using unreal mode
    mov esi, TEMP_BUFFER
    mov edi, KERNEL_LOAD_ADDR
    mov ecx, KERNEL_SECTORS * 512 / 4   ; Copy dwords

    ; Use a20 gate and unreal mode to copy
.copy_loop:
    mov eax, [esi]
    mov [edi], eax
    add esi, 4
    add edi, 4
    dec ecx
    jnz .copy_loop

    clc
    ret

.error:
    stc
    ret

; ==============================================================================
; Print String (16-bit)
; ==============================================================================
print_string:
    pusha
.loop:
    lodsb
    test al, al
    jz .done
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp .loop
.done:
    popa
    ret

halt16:
    cli
    hlt
    jmp halt16

; ==============================================================================
; 32-bit Protected Mode Entry
; ==============================================================================
[BITS 32]
protected_mode_entry:
    ; Set up segment registers
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x90000

    ; Set up page tables for long mode
    call setup_page_tables

    ; Enable PAE
    mov eax, cr4
    or eax, CR4_PAE
    mov cr4, eax

    ; Load PML4 address
    mov eax, PML4_ADDR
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

    ; Load 64-bit GDT and jump to long mode
    lgdt [gdt64_descriptor]
    jmp 0x08:long_mode_entry

; ==============================================================================
; Setup Page Tables for Long Mode
; Identity map first 2MB + map kernel at higher half
; ==============================================================================
setup_page_tables:
    ; Clear page table area
    mov edi, PML4_ADDR
    mov ecx, 4096 * 4 / 4   ; 4 pages, dwords
    xor eax, eax
    rep stosd

    ; PML4[0] -> PDPT (identity map)
    mov dword [PML4_ADDR], PDPT_ADDR | PTE_PRESENT | PTE_WRITABLE

    ; PML4[511] -> PDPT (higher half kernel at 0xFFFFFFFF80000000)
    mov dword [PML4_ADDR + 511 * 8], PDPT_ADDR | PTE_PRESENT | PTE_WRITABLE

    ; PDPT[0] -> PD (identity)
    mov dword [PDPT_ADDR], PD_ADDR | PTE_PRESENT | PTE_WRITABLE

    ; PDPT[510] -> PD (for higher half)
    mov dword [PDPT_ADDR + 510 * 8], PD_ADDR | PTE_PRESENT | PTE_WRITABLE

    ; PD: Map first 2MB using 2MB pages
    mov dword [PD_ADDR], 0x00000000 | PTE_PRESENT | PTE_WRITABLE | PTE_HUGE

    ; Map more pages for kernel (first 8MB)
    mov dword [PD_ADDR + 8], 0x00200000 | PTE_PRESENT | PTE_WRITABLE | PTE_HUGE
    mov dword [PD_ADDR + 16], 0x00400000 | PTE_PRESENT | PTE_WRITABLE | PTE_HUGE
    mov dword [PD_ADDR + 24], 0x00600000 | PTE_PRESENT | PTE_WRITABLE | PTE_HUGE

    ret

; ==============================================================================
; 64-bit Long Mode Entry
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

    ; Set up stack
    mov rsp, 0x90000

    ; Clear screen
    mov edi, 0xB8000
    mov rax, 0x0F200F200F200F20     ; White space characters
    mov ecx, 500                     ; 2000 bytes / 8 = 250 * 2
    rep stosq

    ; Print success message
    mov rdi, 0xB8000
    mov rsi, msg_long_mode
    call print_string64

    ; Pass boot info to kernel
    mov rdi, memory_map             ; First argument: memory map address
    mov rsi, [memory_map_count]     ; Second argument: entry count

    ; Jump to kernel
    mov rax, KERNEL_LOAD_ADDR
    jmp rax

; ==============================================================================
; Print String (64-bit, VGA text mode)
; RDI = VGA buffer address
; RSI = string address
; ==============================================================================
print_string64:
    push rax
    push rdi
.loop:
    lodsb
    test al, al
    jz .done
    mov ah, 0x0F            ; White on black
    stosw
    jmp .loop
.done:
    pop rdi
    pop rax
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

boot_drive:         db 0
memory_map_count:   dw 0

; Messages
msg_stage2:         db "Stage2 loaded", 13, 10, 0
msg_a20:            db "A20 enabled", 13, 10, 0
msg_mmap:           db "Memory map obtained", 13, 10, 0
msg_kernel:         db "Kernel loaded", 13, 10, 0
msg_a20_err:        db "A20 Error!", 13, 10, 0
msg_load_err:       db "Load Error!", 13, 10, 0
msg_long_mode:      db "Long Mode Active - Jumping to Kernel", 0

; Disk Address Packet
align 4
disk_packet:
    db 0x10                 ; Size
    db 0                    ; Reserved
dap_sectors:    dw 0        ; Sectors to read
dap_offset:     dw 0        ; Offset
dap_segment:    dw 0        ; Segment
dap_lba_low:    dd 0        ; LBA low
dap_lba_high:   dd 0        ; LBA high

; 32-bit GDT for protected mode transition
align 16
gdt32_start:
    dq 0                            ; Null descriptor
    ; Code segment
    dw 0xFFFF                       ; Limit low
    dw 0                            ; Base low
    db 0                            ; Base middle
    db 10011010b                    ; Access: Present, Ring 0, Code, Executable, Readable
    db 11001111b                    ; Flags: 4KB granularity, 32-bit
    db 0                            ; Base high
    ; Data segment
    dw 0xFFFF
    dw 0
    db 0
    db 10010010b                    ; Access: Present, Ring 0, Data, Writable
    db 11001111b
    db 0
gdt32_end:

gdt32_descriptor:
    dw gdt32_end - gdt32_start - 1
    dd gdt32_start

; 64-bit GDT for long mode
align 16
gdt64_start:
    dq 0                            ; Null descriptor
    ; Code segment (64-bit)
    dw 0                            ; Limit (ignored in long mode)
    dw 0                            ; Base low
    db 0                            ; Base middle
    db 10011010b                    ; Access: Present, Ring 0, Code
    db 00100000b                    ; Flags: Long mode
    db 0                            ; Base high
    ; Data segment
    dw 0
    dw 0
    db 0
    db 10010010b                    ; Access: Present, Ring 0, Data
    db 0
    db 0
gdt64_end:

gdt64_descriptor:
    dw gdt64_end - gdt64_start - 1
    dq gdt64_start

; Memory map buffer (E820)
align 8
memory_map:
    times 32 * 24 db 0              ; Space for 32 entries

; ==============================================================================
; Padding to fill sectors
; ==============================================================================
times 16384 - ($ - $$) db 0
