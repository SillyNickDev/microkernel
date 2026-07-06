; ==============================================================================
; MicroKernel - Interrupt Descriptor Table (IDT)
; kernel/idt.asm
;
; Sets up interrupt handlers for CPU exceptions, hardware IRQs, and syscalls
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global idt_init
global idt_set_gate
global irq_handler
global enable_interrupts
global disable_interrupts

; ==============================================================================
; External References
; ==============================================================================
extern kernel_panic
extern scheduler_tick
extern syscall_handler
extern keyboard_store_scancode
extern time_tick

; ==============================================================================
; IDT Initialization
; ==============================================================================
section .text

idt_init:
    push rbx
    push rcx
    push rdx
    push rdi
    push rsi

    ; Initialize PIC (8259)
    call pic_init

    ; Clear IDT
    mov rdi, idt
    mov rcx, 256 * 16
    xor al, al
    rep stosb

    ; Set up exception handlers (0-31)
    mov rdi, 0                      ; Vector number
    mov rsi, isr_0                  ; Handler
    mov rdx, IDT_INTERRUPT_GATE     ; Type
    call idt_set_gate

    mov rdi, 1
    mov rsi, isr_1
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 2
    mov rsi, isr_2
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 3
    mov rsi, isr_3
    mov rdx, IDT_TRAP_GATE
    call idt_set_gate

    mov rdi, 4
    mov rsi, isr_4
    mov rdx, IDT_TRAP_GATE
    call idt_set_gate

    mov rdi, 5
    mov rsi, isr_5
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 6
    mov rsi, isr_6
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 7
    mov rsi, isr_7
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 8
    mov rsi, isr_8
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 10
    mov rsi, isr_10
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 11
    mov rsi, isr_11
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 12
    mov rsi, isr_12
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 13
    mov rsi, isr_13
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 14
    mov rsi, isr_14
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 16
    mov rsi, isr_16
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 17
    mov rsi, isr_17
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 18
    mov rsi, isr_18
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 19
    mov rsi, isr_19
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    ; Set up IRQ handlers (32-47)
    mov rdi, 32                     ; IRQ0 - Timer
    mov rsi, irq_0
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    mov rdi, 33                     ; IRQ1 - Keyboard
    mov rsi, irq_1
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate

    ; Set up remaining IRQs
    mov rcx, 34
.irq_loop:
    cmp rcx, 48
    jge .irq_done
    mov rdi, rcx
    mov rsi, irq_generic
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate
    inc rcx
    jmp .irq_loop
.irq_done:

    ; Set up syscall interrupt (0x80)
    mov rdi, 0x80
    mov rsi, isr_syscall
    mov rdx, IDT_USER_INTERRUPT     ; DPL=3 so user can trigger
    call idt_set_gate

    ; Load IDT
    lidt [idt_ptr]

    pop rsi
    pop rdi
    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Set IDT Gate
; RDI = vector number
; RSI = handler address
; RDX = type/attributes
; ==============================================================================
idt_set_gate:
    push rax
    push rbx
    push rcx

    ; Calculate IDT entry address
    mov rax, rdi
    shl rax, 4                      ; * 16 bytes per entry
    add rax, idt

    ; Offset low (0:15)
    mov rbx, rsi
    mov [rax], bx

    ; Selector
    mov word [rax + 2], GDT_KERNEL_CODE

    ; IST (0 = none, use for double fault, NMI)
    cmp rdi, 8                      ; Double fault
    je .use_ist1
    cmp rdi, 2                      ; NMI
    je .use_ist2
    mov byte [rax + 4], 0
    jmp .set_type

.use_ist1:
    mov byte [rax + 4], 1
    jmp .set_type

.use_ist2:
    mov byte [rax + 4], 2

.set_type:
    ; Type/attributes
    mov [rax + 5], dl

    ; Offset middle (16:31)
    mov rbx, rsi
    shr rbx, 16
    mov [rax + 6], bx

    ; Offset high (32:63)
    mov rbx, rsi
    shr rbx, 32
    mov [rax + 8], ebx

    ; Reserved
    mov dword [rax + 12], 0

    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; PIC Initialization (Remap IRQs to 32-47)
; ==============================================================================
pic_init:
    ; ICW1: Start initialization
    mov al, 0x11
    out 0x20, al                    ; Master PIC
    IO_WAIT
    out 0xA0, al                    ; Slave PIC
    IO_WAIT

    ; ICW2: Vector offsets
    mov al, 32                      ; Master: IRQ 0-7 -> INT 32-39
    out 0x21, al
    IO_WAIT
    mov al, 40                      ; Slave: IRQ 8-15 -> INT 40-47
    out 0xA1, al
    IO_WAIT

    ; ICW3: Cascade configuration
    mov al, 0x04                    ; Master: Slave on IRQ2
    out 0x21, al
    IO_WAIT
    mov al, 0x02                    ; Slave: Cascade identity
    out 0xA1, al
    IO_WAIT

    ; ICW4: Environment info
    mov al, 0x01                    ; 8086 mode
    out 0x21, al
    IO_WAIT
    out 0xA1, al
    IO_WAIT

    ; Mask all interrupts except timer and keyboard
    mov al, 0xFC                    ; Enable IRQ0 (timer) and IRQ1 (keyboard)
    out 0x21, al
    IO_WAIT
    mov al, 0xFF                    ; Mask all slave IRQs for now
    out 0xA1, al
    IO_WAIT

    ret

; ==============================================================================
; Enable/Disable Interrupts
; ==============================================================================
enable_interrupts:
    sti
    ret

disable_interrupts:
    cli
    ret

; ==============================================================================
; Exception Handlers (ISRs)
; ==============================================================================

; Macro for ISR without error code
%macro ISR_NOERRCODE 1
isr_%1:
    push qword 0                    ; Dummy error code
    push qword %1                   ; Interrupt number
    jmp isr_common
%endmacro

; Macro for ISR with error code
%macro ISR_ERRCODE 1
isr_%1:
    push qword %1                   ; Interrupt number (error code already pushed)
    jmp isr_common
%endmacro

; Exception handlers
ISR_NOERRCODE 0                     ; Divide Error
ISR_NOERRCODE 1                     ; Debug
ISR_NOERRCODE 2                     ; NMI
ISR_NOERRCODE 3                     ; Breakpoint
ISR_NOERRCODE 4                     ; Overflow
ISR_NOERRCODE 5                     ; Bound Range Exceeded
ISR_NOERRCODE 6                     ; Invalid Opcode
ISR_NOERRCODE 7                     ; Device Not Available
ISR_ERRCODE   8                     ; Double Fault
ISR_ERRCODE   10                    ; Invalid TSS
ISR_ERRCODE   11                    ; Segment Not Present
ISR_ERRCODE   12                    ; Stack-Segment Fault
ISR_ERRCODE   13                    ; General Protection Fault
ISR_ERRCODE   14                    ; Page Fault
ISR_NOERRCODE 16                    ; x87 FPU Error
ISR_ERRCODE   17                    ; Alignment Check
ISR_NOERRCODE 18                    ; Machine Check
ISR_NOERRCODE 19                    ; SIMD Exception

; Common ISR handler
isr_common:
    PUSH_ALL

    ; Call exception handler
    mov rdi, rsp                    ; Pass pointer to saved registers
    call exception_handler

    POP_ALL
    add rsp, 16                     ; Remove error code and interrupt number
    iretq

; ==============================================================================
; Exception Handler (C-callable)
; RDI = pointer to register state
; ==============================================================================
exception_handler:
    push rbp
    mov rbp, rsp

    ; Get interrupt number
    mov rax, [rdi + 120]            ; Interrupt number offset

    ; Check if it's a known exception
    cmp rax, 32
    jge .unknown

    ; Get exception message
    lea rsi, [exception_messages]
    mov rcx, rax
    shl rcx, 3                      ; * 8 (pointer size)
    add rsi, rcx
    mov rdi, [rsi]

    ; Print exception info
    call kernel_panic

.unknown:
    mov rdi, msg_unknown_exception
    call kernel_panic

    pop rbp
    ret

; ==============================================================================
; IRQ Handlers
; ==============================================================================

; IRQ0 - Timer
irq_0:
    PUSH_ALL

    ; Call scheduler tick and time ticker
    call scheduler_tick
    call time_tick

    ; Send EOI to PIC
    mov al, 0x20
    out 0x20, al

    POP_ALL
    iretq

; IRQ1 - Keyboard
irq_1:
    PUSH_ALL

    ; Read scancode (required to clear interrupt)
    in al, 0x60

    ; Store in keyboard buffer
    movzx eax, al
    mov [last_scancode], al
    mov dil, al
    call keyboard_store_scancode

    ; Send EOI
    mov al, 0x20
    out 0x20, al

    POP_ALL
    iretq

; Generic IRQ handler
irq_generic:
    PUSH_ALL

    ; Send EOI to both PICs (in case it's from slave)
    mov al, 0x20
    out 0xA0, al
    out 0x20, al

    POP_ALL
    iretq

; ==============================================================================
; System Call Interrupt Handler
; ==============================================================================
isr_syscall:
    ; Save user registers
    PUSH_ALL

    ; Call syscall handler
    ; RAX = syscall number, RDI, RSI, RDX, R10, R8, R9 = arguments
    mov rdi, rsp                    ; Pass register state
    call syscall_handler

    ; Return value is in RAX of the saved state

    POP_ALL
    iretq

; ==============================================================================
; Data Section
; ==============================================================================
section .data

; Exception messages
exception_messages:
    dq msg_exc_0, msg_exc_1, msg_exc_2, msg_exc_3
    dq msg_exc_4, msg_exc_5, msg_exc_6, msg_exc_7
    dq msg_exc_8, msg_exc_9, msg_exc_10, msg_exc_11
    dq msg_exc_12, msg_exc_13, msg_exc_14, msg_exc_15
    dq msg_exc_16, msg_exc_17, msg_exc_18, msg_exc_19
    dq msg_exc_20, msg_exc_21, msg_exc_22, msg_exc_23
    dq msg_exc_24, msg_exc_25, msg_exc_26, msg_exc_27
    dq msg_exc_28, msg_exc_29, msg_exc_30, msg_exc_31

msg_exc_0:  db "Division Error", 0
msg_exc_1:  db "Debug Exception", 0
msg_exc_2:  db "NMI Interrupt", 0
msg_exc_3:  db "Breakpoint", 0
msg_exc_4:  db "Overflow", 0
msg_exc_5:  db "BOUND Range Exceeded", 0
msg_exc_6:  db "Invalid Opcode", 0
msg_exc_7:  db "Device Not Available", 0
msg_exc_8:  db "Double Fault", 0
msg_exc_9:  db "Coprocessor Segment Overrun", 0
msg_exc_10: db "Invalid TSS", 0
msg_exc_11: db "Segment Not Present", 0
msg_exc_12: db "Stack-Segment Fault", 0
msg_exc_13: db "General Protection Fault", 0
msg_exc_14: db "Page Fault", 0
msg_exc_15: db "Reserved", 0
msg_exc_16: db "x87 FPU Error", 0
msg_exc_17: db "Alignment Check", 0
msg_exc_18: db "Machine Check", 0
msg_exc_19: db "SIMD Floating-Point", 0
msg_exc_20: db "Virtualization Exception", 0
msg_exc_21: db "Control Protection", 0
msg_exc_22: db "Reserved", 0
msg_exc_23: db "Reserved", 0
msg_exc_24: db "Reserved", 0
msg_exc_25: db "Reserved", 0
msg_exc_26: db "Reserved", 0
msg_exc_27: db "Reserved", 0
msg_exc_28: db "Hypervisor Injection", 0
msg_exc_29: db "VMM Communication", 0
msg_exc_30: db "Security Exception", 0
msg_exc_31: db "Reserved", 0

msg_unknown_exception: db "Unknown Exception", 0

; Last keyboard scancode
last_scancode: db 0

; ==============================================================================
; BSS Section - IDT
; ==============================================================================
section .bss

align 16
idt:
    resb 256 * 16                   ; 256 entries, 16 bytes each

idt_ptr:
    resw 1                          ; Limit
    resq 1                          ; Base
