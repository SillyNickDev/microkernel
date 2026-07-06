; ==============================================================================
; MicroKernel - Keyboard Input Driver
; kernel/keyboard.asm
;
; Maintains a small keyboard buffer and makes incoming scancodes available for
; the console and future shells.
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global keyboard_init
global keyboard_store_scancode
global keyboard_read_scancode
global keyboard_has_input

; ==============================================================================
; Keyboard state
; ==============================================================================
section .data

keyboard_buffer: db 0
keyboard_ready: db 0

; ==============================================================================
; Initialization
; ==============================================================================
section .text

keyboard_init:
    mov byte [keyboard_ready], 0
    mov byte [keyboard_buffer], 0
    ret

; ==============================================================================
; Store a scancode from the IRQ handler
; ==============================================================================
keyboard_store_scancode:
    mov byte [keyboard_buffer], dil
    mov byte [keyboard_ready], 1
    ret

; ==============================================================================
; Return the pending scancode, if any
; ==============================================================================
keyboard_read_scancode:
    cmp byte [keyboard_ready], 0
    je .none

    mov al, [keyboard_buffer]
    mov byte [keyboard_ready], 0
    ret

.none:
    xor al, al
    ret

; ==============================================================================
; Returns 1 if a character is pending, else 0
; ==============================================================================
keyboard_has_input:
    cmp byte [keyboard_ready], 0
    je .none
    mov al, 1
    ret

.none:
    xor al, al
    ret
