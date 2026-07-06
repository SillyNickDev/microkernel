; ==============================================================================
; MicroKernel - Global Descriptor Table (GDT)
; kernel/gdt.asm
;
; Sets up the 64-bit GDT with kernel/user segments and TSS
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global gdt_init
global gdt_load
global tss_set_rsp0

; ==============================================================================
; GDT Initialization
; ==============================================================================
section .text

gdt_init:
    push rbx
    push rcx
    push rdx

    ; Set up TSS
    call tss_init

    ; Calculate TSS base address for GDT entry
    mov rax, tss
    mov word [gdt.tss + 2], ax      ; Base 0:15
    shr rax, 16
    mov byte [gdt.tss + 4], al      ; Base 16:23
    shr rax, 8
    mov byte [gdt.tss + 7], al      ; Base 24:31
    shr rax, 8
    mov dword [gdt.tss + 8], eax    ; Base 32:63

    ; Load GDT
    lgdt [gdt_ptr]

    ; Reload segment registers
    mov ax, GDT_KERNEL_DATA
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; Reload CS using far return
    push GDT_KERNEL_CODE
    lea rax, [.reload_cs]
    push rax
    retfq

.reload_cs:
    ; Load TSS
    mov ax, GDT_TSS
    ltr ax

    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; TSS Initialization
; ==============================================================================
tss_init:
    ; Clear TSS
    mov rdi, tss
    mov rcx, tss_end - tss
    xor al, al
    rep stosb

    ; Set RSP0 (kernel stack for ring 0)
    mov rax, kernel_stack_top
    mov [tss.rsp0], rax

    ; Set IST1 (Interrupt Stack Table entry 1 - for double fault, etc.)
    mov rax, ist1_stack_top
    mov [tss.ist1], rax

    ; Set IST2 (for NMI)
    mov rax, ist2_stack_top
    mov [tss.ist2], rax

    ; Set I/O Map Base Address (no I/O permission bitmap)
    mov word [tss.iopb_offset], tss_end - tss

    ret

; ==============================================================================
; Set RSP0 in TSS (for task switching)
; RDI = new RSP0 value
; ==============================================================================
tss_set_rsp0:
    mov [tss.rsp0], rdi
    ret

; ==============================================================================
; Reload GDT (can be called if GDT is modified)
; ==============================================================================
gdt_load:
    lgdt [gdt_ptr]
    ret

; ==============================================================================
; Data Section - GDT
; ==============================================================================
section .data

align 16
gdt:
    ; Null descriptor (0x00)
    .null:
        dq 0

    ; Kernel Code Segment (0x08)
    ; Base=0, Limit=0, Type=Code Execute/Read, DPL=0, Long Mode
    .kernel_code:
        dw 0x0000               ; Limit 0:15
        dw 0x0000               ; Base 0:15
        db 0x00                 ; Base 16:23
        db 10011010b            ; Access: Present, Ring 0, Code, Executable, Readable
        db 00100000b            ; Flags: Long mode (L=1, D=0)
        db 0x00                 ; Base 24:31

    ; Kernel Data Segment (0x10)
    ; Base=0, Limit=0, Type=Data Read/Write, DPL=0
    .kernel_data:
        dw 0x0000
        dw 0x0000
        db 0x00
        db 10010010b            ; Access: Present, Ring 0, Data, Writable
        db 00000000b            ; Flags
        db 0x00

    ; User Code Segment (0x18)
    ; DPL=3
    .user_code:
        dw 0x0000
        dw 0x0000
        db 0x00
        db 11111010b            ; Access: Present, Ring 3, Code, Executable, Readable
        db 00100000b            ; Flags: Long mode
        db 0x00

    ; User Data Segment (0x20)
    ; DPL=3
    .user_data:
        dw 0x0000
        dw 0x0000
        db 0x00
        db 11110010b            ; Access: Present, Ring 3, Data, Writable
        db 00000000b
        db 0x00

    ; TSS Descriptor (0x28) - 16 bytes for 64-bit TSS
    .tss:
        dw tss_end - tss - 1    ; Limit 0:15
        dw 0                    ; Base 0:15 (filled at runtime)
        db 0                    ; Base 16:23 (filled at runtime)
        db 10001001b            ; Access: Present, Ring 0, TSS Available
        db 00000000b            ; Flags + Limit 16:19
        db 0                    ; Base 24:31 (filled at runtime)
        dd 0                    ; Base 32:63 (filled at runtime)
        dd 0                    ; Reserved
gdt_end:

gdt_ptr:
    dw gdt_end - gdt - 1        ; Limit
    dq gdt                      ; Base

; ==============================================================================
; BSS Section - TSS
; ==============================================================================
section .bss

; Task State Segment (64-bit)
align 16
tss:
    .reserved0:     resd 1      ; Reserved
    .rsp0:          resq 1      ; RSP for Ring 0
    .rsp1:          resq 1      ; RSP for Ring 1
    .rsp2:          resq 1      ; RSP for Ring 2
    .reserved1:     resq 1      ; Reserved
    .ist1:          resq 1      ; IST1
    .ist2:          resq 1      ; IST2
    .ist3:          resq 1      ; IST3
    .ist4:          resq 1      ; IST4
    .ist5:          resq 1      ; IST5
    .ist6:          resq 1      ; IST6
    .ist7:          resq 1      ; IST7
    .reserved2:     resq 1      ; Reserved
    .reserved3:     resw 1      ; Reserved
    .iopb_offset:   resw 1      ; I/O Map Base Address
tss_end:

; External reference to kernel stack
extern kernel_stack_top

; IST stacks (for critical interrupts)
align 16
ist1_stack_bottom:
    resb 4096
ist1_stack_top:

align 16
ist2_stack_bottom:
    resb 4096
ist2_stack_top:
