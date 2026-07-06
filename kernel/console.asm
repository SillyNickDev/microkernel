; ==============================================================================
; MicroKernel - Console Output Layer
; kernel/console.asm
;
; Wraps serial and VGA output so the kernel can present boot messages to both
; debug and display consoles.
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global console_init
global console_putc
global console_write

; ==============================================================================
; External References
; ==============================================================================
extern serial_init
extern serial_write_char
extern vga_init
extern vga_putchar

; ==============================================================================
; Console Initialization
; ==============================================================================
section .text

console_init:
    push rax

    call serial_init
    call vga_init

    pop rax
    ret

; ==============================================================================
; Write a single character to both consoles
; AL = character
; ==============================================================================
console_putc:
    push rdi

    mov dil, al
    call serial_write_char

    mov dil, al
    call vga_putchar

    pop rdi
    ret

; ==============================================================================
; Write a null-terminated string to both consoles
; RDI = string pointer
; ==============================================================================
console_write:
    push rax
    push rdi

.loop:
    mov al, [rdi]
    test al, al
    jz .done

    push rdi
    call console_putc
    pop rdi

    inc rdi
    jmp .loop

.done:
    pop rdi
    pop rax
    ret
