; ==============================================================================
; MicroKernel - VGA Text Mode Driver
; kernel/drivers/vga.asm
;
; Provides VGA text mode output (80x25)
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global vga_init
global vga_clear
global vga_putchar
global vga_print
global vga_print_hex
global vga_set_cursor
global vga_get_cursor
global vga_scroll
global vga_set_color

; ==============================================================================
; VGA Text Mode Initialization
; ==============================================================================
section .text

vga_init:
    push rax
    push rcx
    push rdi

    ; Initialize cursor position
    mov word [vga_cursor_x], 0
    mov word [vga_cursor_y], 0

    ; Set default color (white on black)
    mov byte [vga_color], VGA_ATTR_WHITE

    ; Clear screen
    call vga_clear

    ; Enable cursor
    call vga_enable_cursor

    pop rdi
    pop rcx
    pop rax
    ret

; ==============================================================================
; Enable VGA Hardware Cursor
; ==============================================================================
vga_enable_cursor:
    push rax
    push rdx

    ; Set cursor start line (scanline 14)
    mov dx, 0x3D4
    mov al, 0x0A
    out dx, al
    mov dx, 0x3D5
    mov al, 0x0E                    ; Cursor start
    out dx, al

    ; Set cursor end line (scanline 15)
    mov dx, 0x3D4
    mov al, 0x0B
    out dx, al
    mov dx, 0x3D5
    mov al, 0x0F                    ; Cursor end
    out dx, al

    pop rdx
    pop rax
    ret

; ==============================================================================
; Update Hardware Cursor Position
; ==============================================================================
vga_update_cursor:
    push rax
    push rbx
    push rcx
    push rdx

    ; Calculate linear position
    movzx eax, word [vga_cursor_y]
    mov ecx, VGA_WIDTH
    mul ecx
    movzx ebx, word [vga_cursor_x]
    add eax, ebx

    ; Set cursor position (low byte)
    mov dx, 0x3D4
    mov al, 0x0F
    out dx, al
    mov dx, 0x3D5
    mov al, bl
    push rax
    mov eax, ebx
    movzx ebx, word [vga_cursor_y]
    imul ebx, VGA_WIDTH
    add eax, ebx
    mov ebx, eax
    pop rax
    mov al, bl
    out dx, al

    ; Set cursor position (high byte)
    mov dx, 0x3D4
    mov al, 0x0E
    out dx, al
    mov dx, 0x3D5
    mov al, bh
    out dx, al

    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Clear Screen
; ==============================================================================
vga_clear:
    push rax
    push rcx
    push rdi

    mov rdi, VGA_TEXT_BUFFER
    mov ah, [vga_color]
    mov al, ' '
    mov rcx, VGA_WIDTH * VGA_HEIGHT
    rep stosw

    ; Reset cursor
    mov word [vga_cursor_x], 0
    mov word [vga_cursor_y], 0
    call vga_update_cursor

    pop rdi
    pop rcx
    pop rax
    ret

; ==============================================================================
; Put Character at Current Position
; DIL = character
; ==============================================================================
vga_putchar:
    push rax
    push rbx
    push rcx
    push rdx
    push rdi

    movzx eax, dil                  ; Character

    ; Handle special characters
    cmp al, 10                      ; Newline
    je .newline

    cmp al, 13                      ; Carriage return
    je .carriage_return

    cmp al, 8                       ; Backspace
    je .backspace

    cmp al, 9                       ; Tab
    je .tab

    ; Regular character - write to screen
    movzx ebx, word [vga_cursor_y]
    imul ebx, VGA_WIDTH
    movzx ecx, word [vga_cursor_x]
    add ebx, ecx
    shl ebx, 1                      ; * 2 (char + attr)

    mov rdi, VGA_TEXT_BUFFER
    add rdi, rbx

    mov ah, [vga_color]
    mov [rdi], ax

    ; Advance cursor
    inc word [vga_cursor_x]
    cmp word [vga_cursor_x], VGA_WIDTH
    jl .done

    ; Wrap to next line
    mov word [vga_cursor_x], 0
    inc word [vga_cursor_y]
    jmp .check_scroll

.newline:
    mov word [vga_cursor_x], 0
    inc word [vga_cursor_y]
    jmp .check_scroll

.carriage_return:
    mov word [vga_cursor_x], 0
    jmp .done

.backspace:
    cmp word [vga_cursor_x], 0
    je .done
    dec word [vga_cursor_x]

    ; Clear character at cursor
    movzx ebx, word [vga_cursor_y]
    imul ebx, VGA_WIDTH
    movzx ecx, word [vga_cursor_x]
    add ebx, ecx
    shl ebx, 1

    mov rdi, VGA_TEXT_BUFFER
    add rdi, rbx
    mov ah, [vga_color]
    mov al, ' '
    mov [rdi], ax
    jmp .done

.tab:
    ; Move to next 8-character boundary
    movzx eax, word [vga_cursor_x]
    add eax, 8
    and eax, ~7
    cmp eax, VGA_WIDTH
    jl .tab_ok
    mov eax, 0
    inc word [vga_cursor_y]
.tab_ok:
    mov [vga_cursor_x], ax
    jmp .check_scroll

.check_scroll:
    cmp word [vga_cursor_y], VGA_HEIGHT
    jl .done
    call vga_scroll
    mov word [vga_cursor_y], VGA_HEIGHT - 1

.done:
    call vga_update_cursor

    pop rdi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Print String
; RDI = pointer to null-terminated string
; ==============================================================================
vga_print:
    push rax
    push rdi

.loop:
    mov al, [rdi]
    test al, al
    jz .done

    push rdi
    movzx edi, al
    call vga_putchar
    pop rdi

    inc rdi
    jmp .loop

.done:
    pop rdi
    pop rax
    ret

; ==============================================================================
; Print Hex Value
; RDI = value to print
; RSI = number of digits (1-16)
; ==============================================================================
vga_print_hex:
    push rax
    push rbx
    push rcx
    push rdx

    mov rax, rdi                    ; Value
    mov rcx, rsi                    ; Digits

    ; Print "0x" prefix
    push rax
    push rcx
    mov dil, '0'
    call vga_putchar
    mov dil, 'x'
    call vga_putchar
    pop rcx
    pop rax

    ; Calculate starting bit position
    mov rbx, rcx
    dec rbx
    shl rbx, 2                      ; * 4 bits per digit

.print_loop:
    test rcx, rcx
    jz .done

    ; Get nibble
    mov rdx, rax
    push rcx
    mov cl, bl
    shr rdx, cl
    pop rcx
    and rdx, 0x0F

    ; Convert to ASCII
    cmp dl, 10
    jl .digit
    add dl, 'A' - 10
    jmp .print_digit
.digit:
    add dl, '0'

.print_digit:
    push rax
    push rbx
    push rcx
    movzx edi, dl
    call vga_putchar
    pop rcx
    pop rbx
    pop rax

    sub bl, 4
    dec rcx
    jmp .print_loop

.done:
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Scroll Screen Up One Line
; ==============================================================================
vga_scroll:
    push rax
    push rcx
    push rsi
    push rdi

    ; Copy lines 1-24 to 0-23
    mov rdi, VGA_TEXT_BUFFER
    mov rsi, VGA_TEXT_BUFFER + VGA_WIDTH * 2
    mov rcx, VGA_WIDTH * (VGA_HEIGHT - 1)
    rep movsw

    ; Clear last line
    mov rdi, VGA_TEXT_BUFFER + VGA_WIDTH * (VGA_HEIGHT - 1) * 2
    mov ah, [vga_color]
    mov al, ' '
    mov rcx, VGA_WIDTH
    rep stosw

    pop rdi
    pop rsi
    pop rcx
    pop rax
    ret

; ==============================================================================
; Set Cursor Position
; DIL = X (column)
; SIL = Y (row)
; ==============================================================================
vga_set_cursor:
    movzx eax, dil
    cmp eax, VGA_WIDTH
    jge .invalid
    mov [vga_cursor_x], ax

    movzx eax, sil
    cmp eax, VGA_HEIGHT
    jge .invalid
    mov [vga_cursor_y], ax

    call vga_update_cursor

.invalid:
    ret

; ==============================================================================
; Get Cursor Position
; Returns: AX = X, DX = Y
; ==============================================================================
vga_get_cursor:
    mov ax, [vga_cursor_x]
    mov dx, [vga_cursor_y]
    ret

; ==============================================================================
; Set Text Color
; DIL = color attribute
; ==============================================================================
vga_set_color:
    mov [vga_color], dil
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

vga_cursor_x:   dw 0
vga_cursor_y:   dw 0
vga_color:      db VGA_ATTR_WHITE
