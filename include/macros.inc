; ==============================================================================
; MicroKernel - Common Assembly Macros
; include/macros.inc
; ==============================================================================

%ifndef MACROS_INC
%define MACROS_INC

; ==============================================================================
; Version Information
; ==============================================================================
%define KERNEL_VERSION_MAJOR    0
%define KERNEL_VERSION_MINOR    1
%define KERNEL_VERSION_PATCH    0

; ==============================================================================
; Memory Layout Constants
; ==============================================================================
%define KERNEL_PHYS_BASE        0x100000        ; 1MB - kernel physical load address
%define KERNEL_VIRT_BASE        0xFFFFFFFF80000000  ; Higher half kernel
%define KERNEL_STACK_SIZE       0x4000          ; 16KB kernel stack
%define PAGE_SIZE               0x1000          ; 4KB pages
%define KERNEL_HEAP_START       0x200000        ; 2MB
%define KERNEL_HEAP_SIZE        0x100000        ; 1MB initial heap

; ==============================================================================
; GDT Selectors
; ==============================================================================
%define GDT_NULL                0x00
%define GDT_KERNEL_CODE         0x08
%define GDT_KERNEL_DATA         0x10
%define GDT_USER_CODE           0x18
%define GDT_USER_DATA           0x20
%define GDT_TSS                 0x28

; ==============================================================================
; CPU Control Register Bits
; ==============================================================================
; CR0 Bits
%define CR0_PE                  (1 << 0)        ; Protection Enable
%define CR0_MP                  (1 << 1)        ; Monitor Coprocessor
%define CR0_EM                  (1 << 2)        ; Emulation
%define CR0_TS                  (1 << 3)        ; Task Switched
%define CR0_ET                  (1 << 4)        ; Extension Type
%define CR0_NE                  (1 << 5)        ; Numeric Error
%define CR0_WP                  (1 << 16)       ; Write Protect
%define CR0_AM                  (1 << 18)       ; Alignment Mask
%define CR0_NW                  (1 << 29)       ; Not Write-through
%define CR0_CD                  (1 << 30)       ; Cache Disable
%define CR0_PG                  (1 << 31)       ; Paging Enable

; CR4 Bits
%define CR4_VME                 (1 << 0)        ; Virtual-8086 Mode Extensions
%define CR4_PVI                 (1 << 1)        ; Protected-Mode Virtual Interrupts
%define CR4_TSD                 (1 << 2)        ; Time Stamp Disable
%define CR4_DE                  (1 << 3)        ; Debugging Extensions
%define CR4_PSE                 (1 << 4)        ; Page Size Extensions
%define CR4_PAE                 (1 << 5)        ; Physical Address Extension
%define CR4_MCE                 (1 << 6)        ; Machine Check Enable
%define CR4_PGE                 (1 << 7)        ; Page Global Enable
%define CR4_PCE                 (1 << 8)        ; Performance Counter Enable
%define CR4_OSFXSR              (1 << 9)        ; OS FXSAVE/FXRSTOR Support
%define CR4_OSXMMEXCPT          (1 << 10)       ; OS Unmasked Exception Support
%define CR4_FSGSBASE            (1 << 16)       ; Enable RDFSBASE etc
%define CR4_OSXSAVE             (1 << 18)       ; XSAVE and Processor Extended States

; EFER MSR Bits
%define MSR_EFER                0xC0000080
%define EFER_SCE                (1 << 0)        ; System Call Enable
%define EFER_LME                (1 << 8)        ; Long Mode Enable
%define EFER_LMA                (1 << 10)       ; Long Mode Active
%define EFER_NXE                (1 << 11)       ; No-Execute Enable

; ==============================================================================
; Page Table Bits
; ==============================================================================
%define PTE_PRESENT             (1 << 0)
%define PTE_WRITABLE            (1 << 1)
%define PTE_USER                (1 << 2)
%define PTE_WRITE_THROUGH       (1 << 3)
%define PTE_CACHE_DISABLE       (1 << 4)
%define PTE_ACCESSED            (1 << 5)
%define PTE_DIRTY               (1 << 6)
%define PTE_HUGE                (1 << 7)
%define PTE_GLOBAL              (1 << 8)
%define PTE_NO_EXECUTE          (1 << 63)

; ==============================================================================
; I/O Port Macros
; ==============================================================================

; Output byte to port
%macro OUTB 2
    mov al, %2
    mov dx, %1
    out dx, al
%endmacro

; Input byte from port
%macro INB 1
    mov dx, %1
    in al, dx
%endmacro

; I/O wait (for slow devices)
%macro IO_WAIT 0
    out 0x80, al
%endmacro

; ==============================================================================
; Serial Port Constants (COM1)
; ==============================================================================
%define COM1_PORT               0x3F8
%define COM1_DATA               (COM1_PORT + 0)
%define COM1_INT_ENABLE         (COM1_PORT + 1)
%define COM1_FIFO_CTRL          (COM1_PORT + 2)
%define COM1_LINE_CTRL          (COM1_PORT + 3)
%define COM1_MODEM_CTRL         (COM1_PORT + 4)
%define COM1_LINE_STATUS        (COM1_PORT + 5)

; ==============================================================================
; VGA Text Mode Constants
; ==============================================================================
%define VGA_TEXT_BUFFER         0xB8000
%define VGA_WIDTH               80
%define VGA_HEIGHT              25
%define VGA_ATTR_WHITE          0x0F
%define VGA_ATTR_GREEN          0x0A
%define VGA_ATTR_RED            0x0C
%define VGA_ATTR_BLUE           0x09

; ==============================================================================
; Interrupt Numbers
; ==============================================================================
%define INT_DIVIDE_ERROR        0
%define INT_DEBUG               1
%define INT_NMI                 2
%define INT_BREAKPOINT          3
%define INT_OVERFLOW            4
%define INT_BOUND_RANGE         5
%define INT_INVALID_OPCODE      6
%define INT_DEVICE_NOT_AVAIL    7
%define INT_DOUBLE_FAULT        8
%define INT_INVALID_TSS         10
%define INT_SEGMENT_NOT_PRESENT 11
%define INT_STACK_FAULT         12
%define INT_GENERAL_PROTECTION  13
%define INT_PAGE_FAULT          14
%define INT_X87_FPU             16
%define INT_ALIGNMENT_CHECK     17
%define INT_MACHINE_CHECK       18
%define INT_SIMD                19

; PIC IRQs (remapped to 32-47)
%define IRQ_BASE                32
%define IRQ_TIMER               (IRQ_BASE + 0)
%define IRQ_KEYBOARD            (IRQ_BASE + 1)
%define IRQ_CASCADE             (IRQ_BASE + 2)
%define IRQ_COM2                (IRQ_BASE + 3)
%define IRQ_COM1                (IRQ_BASE + 4)
%define IRQ_LPT2                (IRQ_BASE + 5)
%define IRQ_FLOPPY              (IRQ_BASE + 6)
%define IRQ_LPT1                (IRQ_BASE + 7)
%define IRQ_RTC                 (IRQ_BASE + 8)
%define IRQ_MOUSE               (IRQ_BASE + 12)
%define IRQ_FPU                 (IRQ_BASE + 13)
%define IRQ_ATA_PRIMARY         (IRQ_BASE + 14)
%define IRQ_ATA_SECONDARY       (IRQ_BASE + 15)

; System call interrupt
%define INT_SYSCALL             0x80

; ==============================================================================
; System Call Numbers
; ==============================================================================
%define SYS_EXIT                0
%define SYS_WRITE               1
%define SYS_READ                2
%define SYS_OPEN                3
%define SYS_CLOSE               4
%define SYS_FORK                5
%define SYS_EXEC                6
%define SYS_WAIT                7
%define SYS_GETPID              8
%define SYS_SLEEP               9
%define SYS_YIELD               10
%define SYS_SEND                11
%define SYS_RECV                12
%define SYS_MMAP                13
%define SYS_MUNMAP              14

; ==============================================================================
; Task/Process Constants
; ==============================================================================
%define MAX_TASKS               64
%define TASK_RUNNING            0
%define TASK_READY              1
%define TASK_BLOCKED            2
%define TASK_ZOMBIE             3

; ==============================================================================
; Utility Macros
; ==============================================================================

; Push all general purpose registers (64-bit)
%macro PUSH_ALL 0
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15
%endmacro

; Pop all general purpose registers (64-bit)
%macro POP_ALL 0
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
%endmacro

; Create an IDT entry
; %1 = handler address, %2 = selector, %3 = type/attributes
%macro IDT_ENTRY 3
    dw (%1) & 0xFFFF                ; Offset low
    dw %2                            ; Selector
    db 0                             ; IST (0 = none)
    db %3                            ; Type and attributes
    dw ((%1) >> 16) & 0xFFFF        ; Offset middle
    dd ((%1) >> 32) & 0xFFFFFFFF    ; Offset high
    dd 0                             ; Reserved
%endmacro

; IDT Gate Types
%define IDT_INTERRUPT_GATE      0x8E    ; Present, DPL=0, 64-bit interrupt gate
%define IDT_TRAP_GATE           0x8F    ; Present, DPL=0, 64-bit trap gate
%define IDT_USER_INTERRUPT      0xEE    ; Present, DPL=3, 64-bit interrupt gate

; Align to page boundary
%macro PAGE_ALIGN 0
    align PAGE_SIZE
%endmacro

; Zero a memory region
; %1 = destination, %2 = size in bytes
%macro ZERO_MEMORY 2
    mov rdi, %1
    mov rcx, %2
    xor al, al
    rep stosb
%endmacro

; Copy memory
; %1 = dest, %2 = src, %3 = size
%macro COPY_MEMORY 3
    mov rdi, %1
    mov rsi, %2
    mov rcx, %3
    rep movsb
%endmacro

; Debug breakpoint (for debugging with GDB)
%macro BREAKPOINT 0
    xchg bx, bx     ; Bochs magic breakpoint
%endmacro

; Halt CPU (for fatal errors)
%macro HALT 0
    cli
    hlt
    jmp $ - 2
%endmacro

; String length calculation helper
%macro STRLEN 2
    ; %1 = destination register for length
    ; %2 = string address
    push rdi
    push rcx
    mov rdi, %2
    xor rcx, rcx
    not rcx
    xor al, al
    repne scasb
    not rcx
    dec rcx
    mov %1, rcx
    pop rcx
    pop rdi
%endmacro

%endif ; MACROS_INC
