; ==============================================================================
; MicroKernel - Unified Kernel Entry Point
; kernel/entry.asm
;
; This is the main kernel entry point that initializes the system
; regardless of boot method (BIOS, UEFI, or Multiboot2)
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; External References
; ==============================================================================
extern gdt_init
extern idt_init
extern memory_init
extern scheduler_init
extern syscall_init
extern ipc_init
extern serial_init
extern vga_init
extern console_init
extern console_write
extern cpu_init
extern cpu_get_vendor_string
extern cpu_get_brand_string
extern time_init
extern keyboard_init

; ==============================================================================
; Global Exports
; ==============================================================================
global kernel_main
global kernel_panic
global boot_info_ptr
global kernel_stack_top

; ==============================================================================
; Kernel Entry Point
; RDI = pointer to boot info structure (format depends on boot method)
; RSI = additional parameter (memory map count for BIOS, etc.)
; ==============================================================================
section .text

kernel_main:
    ; Save boot info pointer
    mov [boot_info_ptr], rdi
    mov [boot_info_param], rsi

    ; Set up kernel stack
    mov rsp, kernel_stack_top

    ; Clear direction flag
    cld

    ; Initialize serial port for early debug output
    call serial_init

    ; Initialize console layer and hardware services
    call console_init
    call cpu_init
    call time_init
    call keyboard_init

    ; Print boot message
    mov rdi, msg_boot
    call kprint

    ; Report CPU information
    mov rdi, msg_cpu
    call console_write
    call cpu_get_vendor_string
    mov rdi, rax
    call console_write
    mov rdi, msg_cpu_brand
    call console_write
    call cpu_get_brand_string
    mov rdi, rax
    call console_write

    ; Initialize GDT with TSS
    mov rdi, msg_gdt
    call kprint
    call gdt_init

    ; Initialize IDT
    mov rdi, msg_idt
    call kprint
    call idt_init

    ; Initialize memory manager
    mov rdi, msg_memory
    call kprint
    mov rdi, [boot_info_ptr]
    mov rsi, [boot_info_param]
    call memory_init

    ; Initialize system call interface
    mov rdi, msg_syscall
    call kprint
    call syscall_init

    ; Initialize IPC
    mov rdi, msg_ipc
    call kprint
    call ipc_init

    ; Initialize VGA driver
    mov rdi, msg_vga
    call kprint
    call vga_init

    ; Print success message to VGA
    mov rdi, msg_ready
    call vga_print

    ; Initialize scheduler (this will enable interrupts)
    mov rdi, msg_scheduler
    call kprint
    call scheduler_init

    ; Scheduler returns here only if no tasks to run
    mov rdi, msg_idle
    call kprint

    ; Enter idle loop
.idle_loop:
    sti
    hlt
    jmp .idle_loop

; ==============================================================================
; Kernel Panic - Halt system with error message
; RDI = error message pointer
; ==============================================================================
kernel_panic:
    cli

    ; Save error message
    push rdi

    ; Print to serial
    mov rdi, msg_panic
    call kprint
    pop rdi
    call kprint

    ; Print to VGA in red
    mov esi, 0x4F                   ; White on red
    call vga_print_color

    ; Halt
    HALT

; ==============================================================================
; Early Kernel Print (to serial)
; RDI = null-terminated string
; ==============================================================================
kprint:
    push rax
    push rdx
    push rdi

.loop:
    mov al, [rdi]
    test al, al
    jz .done

    ; Wait for transmit buffer empty
.wait:
    mov dx, COM1_LINE_STATUS
    in al, dx
    test al, 0x20
    jz .wait

    ; Send character
    mov al, [rdi]
    mov dx, COM1_DATA
    out dx, al

    inc rdi
    jmp .loop

.done:
    pop rdi
    pop rdx
    pop rax
    ret

; ==============================================================================
; VGA Print (uses VGA driver)
; RDI = string pointer
; ==============================================================================
vga_print:
    push rax
    push rbx
    push rcx
    push rdx
    push rdi
    push rsi

    mov rsi, rdi
    mov rdi, [vga_cursor]

.loop:
    lodsb
    test al, al
    jz .done

    cmp al, 10                      ; Newline
    je .newline

    cmp al, 13                      ; Carriage return
    je .carriage_return

    ; Print character
    mov ah, 0x0F                    ; White on black
    mov [rdi], ax
    add rdi, 2
    jmp .loop

.newline:
    ; Move to next line
    mov rax, rdi
    sub rax, VGA_TEXT_BUFFER
    xor rdx, rdx
    mov rcx, VGA_WIDTH * 2
    div rcx
    inc rax
    mul rcx
    add rax, VGA_TEXT_BUFFER
    mov rdi, rax
    jmp .loop

.carriage_return:
    ; Move to start of line
    mov rax, rdi
    sub rax, VGA_TEXT_BUFFER
    xor rdx, rdx
    mov rcx, VGA_WIDTH * 2
    div rcx
    mul rcx
    add rax, VGA_TEXT_BUFFER
    mov rdi, rax
    jmp .loop

.done:
    mov [vga_cursor], rdi

    pop rsi
    pop rdi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; VGA Print with Color
; RDI = string pointer
; ESI = color attribute
; ==============================================================================
vga_print_color:
    push rax
    push rbx
    push rcx
    push rdx
    push rdi
    push rsi

    mov rbx, rsi                    ; Save color
    mov rsi, rdi
    mov rdi, [vga_cursor]

.loop:
    lodsb
    test al, al
    jz .done

    cmp al, 10
    je .newline

    mov ah, bl                      ; Use specified color
    mov [rdi], ax
    add rdi, 2
    jmp .loop

.newline:
    mov rax, rdi
    sub rax, VGA_TEXT_BUFFER
    xor rdx, rdx
    mov rcx, VGA_WIDTH * 2
    div rcx
    inc rax
    mul rcx
    add rax, VGA_TEXT_BUFFER
    mov rdi, rax
    jmp .loop

.done:
    mov [vga_cursor], rdi

    pop rsi
    pop rdi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

; Boot information
boot_info_ptr:      dq 0
boot_info_param:    dq 0

; VGA cursor position
vga_cursor:         dq VGA_TEXT_BUFFER

; Boot messages
msg_boot:       db "[KERNEL] MicroKernel v0.1.0 starting...", 13, 10, 0
msg_cpu:        db "[KERNEL] CPU: ", 0
msg_cpu_brand:  db 13, 10, "[KERNEL] Brand: ", 0
msg_gdt:        db "[KERNEL] Initializing GDT...", 13, 10, 0
msg_idt:        db "[KERNEL] Initializing IDT...", 13, 10, 0
msg_memory:     db "[KERNEL] Initializing memory manager...", 13, 10, 0
msg_syscall:    db "[KERNEL] Initializing system calls...", 13, 10, 0
msg_ipc:        db "[KERNEL] Initializing IPC...", 13, 10, 0
msg_vga:        db "[KERNEL] Initializing VGA driver...", 13, 10, 0
msg_scheduler:  db "[KERNEL] Starting scheduler...", 13, 10, 0
msg_ready:      db "MicroKernel v0.1.0 Ready", 10, 0
msg_idle:       db "[KERNEL] Entering idle loop", 13, 10, 0
msg_panic:      db "[PANIC] ", 0

; ==============================================================================
; BSS Section
; ==============================================================================
section .bss

; Kernel stack (16KB)
align 16
kernel_stack_bottom:
    resb KERNEL_STACK_SIZE
kernel_stack_top:
