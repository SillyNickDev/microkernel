; ==============================================================================
; MicroKernel - Serial Port Driver (COM1)
; kernel/drivers/serial.asm
;
; Provides serial port I/O for debugging and console
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global serial_init
global serial_write_char
global serial_write_string
global serial_read_char
global serial_available

; ==============================================================================
; Serial Port Initialization
; ==============================================================================
section .text

serial_init:
    push rax
    push rdx

    ; Disable interrupts
    mov dx, COM1_INT_ENABLE
    xor al, al
    out dx, al

    ; Enable DLAB (Divisor Latch Access Bit)
    mov dx, COM1_LINE_CTRL
    mov al, 0x80
    out dx, al

    ; Set divisor to 1 (115200 baud)
    mov dx, COM1_DATA               ; DLL
    mov al, 0x01
    out dx, al

    mov dx, COM1_INT_ENABLE         ; DLH
    xor al, al
    out dx, al

    ; 8 bits, no parity, 1 stop bit
    mov dx, COM1_LINE_CTRL
    mov al, 0x03
    out dx, al

    ; Enable FIFO, clear, 14-byte threshold
    mov dx, COM1_FIFO_CTRL
    mov al, 0xC7
    out dx, al

    ; Enable IRQs, RTS/DSR set
    mov dx, COM1_MODEM_CTRL
    mov al, 0x0B
    out dx, al

    ; Test serial port (loopback mode)
    mov dx, COM1_MODEM_CTRL
    mov al, 0x1E                    ; Loopback mode
    out dx, al

    ; Send test byte
    mov dx, COM1_DATA
    mov al, 0xAE
    out dx, al

    ; Check if we receive same byte
    mov dx, COM1_DATA
    in al, dx
    cmp al, 0xAE
    jne .init_failed

    ; Disable loopback, set normal operation
    mov dx, COM1_MODEM_CTRL
    mov al, 0x0F
    out dx, al

    ; Serial init success
    mov byte [serial_initialized], 1

    ; Print init message
    mov rdi, serial_init_msg
    call serial_write_string

    pop rdx
    pop rax
    ret

.init_failed:
    mov byte [serial_initialized], 0
    pop rdx
    pop rax
    ret

; ==============================================================================
; Write Character to Serial Port
; DIL = character to write
; ==============================================================================
serial_write_char:
    push rax
    push rdx

    ; Check if initialized
    cmp byte [serial_initialized], 0
    je .done

    ; Wait for transmit buffer to be empty
.wait_transmit:
    mov dx, COM1_LINE_STATUS
    in al, dx
    test al, 0x20                   ; Transmit buffer empty?
    jz .wait_transmit

    ; Send character
    mov dx, COM1_DATA
    mov al, dil
    out dx, al

.done:
    pop rdx
    pop rax
    ret

; ==============================================================================
; Write String to Serial Port
; RDI = pointer to null-terminated string
; ==============================================================================
serial_write_string:
    push rax
    push rdi

    ; Check if initialized
    cmp byte [serial_initialized], 0
    je .done

.loop:
    mov al, [rdi]
    test al, al
    jz .done

    push rdi
    movzx edi, al
    call serial_write_char
    pop rdi

    inc rdi
    jmp .loop

.done:
    pop rdi
    pop rax
    ret

; ==============================================================================
; Read Character from Serial Port (blocking)
; Returns: AL = character read
; ==============================================================================
serial_read_char:
    push rdx

    ; Check if initialized
    cmp byte [serial_initialized], 0
    je .not_init

    ; Wait for data
.wait_data:
    mov dx, COM1_LINE_STATUS
    in al, dx
    test al, 0x01                   ; Data ready?
    jz .wait_data

    ; Read character
    mov dx, COM1_DATA
    in al, dx

    pop rdx
    ret

.not_init:
    xor al, al
    pop rdx
    ret

; ==============================================================================
; Check if Data Available
; Returns: AL = 1 if data available, 0 otherwise
; ==============================================================================
serial_available:
    push rdx

    ; Check if initialized
    cmp byte [serial_initialized], 0
    je .no_data

    mov dx, COM1_LINE_STATUS
    in al, dx
    and al, 0x01
    jmp .done

.no_data:
    xor al, al

.done:
    pop rdx
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

serial_initialized: db 0
serial_init_msg:    db "[SERIAL] COM1 initialized at 115200 baud", 13, 10, 0
