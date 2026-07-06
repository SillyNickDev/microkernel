# MicroKernel Extension Guide

This guide explains how to extend the MicroKernel with new features.

## Architecture Overview

```text
┌─────────────────────────────────────────────────────────┐
│                    User Space                            │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐              │
│  │  Task 1  │  │  Task 2  │  │  Task N  │              │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘              │
│       │             │             │                     │
│       └─────────────┼─────────────┘                     │
│                     │ System Calls (INT 0x80 / SYSCALL) │
├─────────────────────┼───────────────────────────────────┤
│                     ▼                                   │
│  ┌─────────────────────────────────────────────────┐   │
│  │              System Call Interface               │   │
│  │                 (syscall.asm)                    │   │
│  └─────────────────────────────────────────────────┘   │
│                     │                                   │
│     ┌───────────────┼───────────────┐                  │
│     ▼               ▼               ▼                  │
│  ┌──────┐     ┌──────────┐    ┌─────────┐             │
│  │ IPC  │     │ Scheduler │    │ Memory  │             │
│  └──────┘     └──────────┘    └─────────┘             │
│                     │                                   │
│  ┌─────────────────────────────────────────────────┐   │
│  │                    IDT/GDT                       │   │
│  └─────────────────────────────────────────────────┘   │
│                     │                                   │
│  ┌─────────────────────────────────────────────────┐   │
│  │                   Drivers                        │   │
│  │   ┌────────┐  ┌─────┐  ┌──────────┐            │   │
│  │   │ Serial │  │ VGA │  │ Keyboard │            │   │
│  │   └────────┘  └─────┘  └──────────┘            │   │
│  └─────────────────────────────────────────────────┘   │
│                     │                                   │
│                  Hardware                               │
└─────────────────────────────────────────────────────────┘
```

## Adding a New Kernel Service

The kernel now includes a few reusable service modules that can be extended without touching the core boot path:

- [kernel/console.asm](../kernel/console.asm) — routes boot and debug output to both serial and VGA.
- [kernel/cpu.asm](../kernel/cpu.asm) — probes CPUID feature flags and exposes vendor/brand strings.
- [kernel/keyboard.asm](../kernel/keyboard.asm) — captures keyboard scancode input for future shells.
- [kernel/time.asm](../kernel/time.asm) — provides monotonic ticks and basic uptime tracking.

To add another service, create a new assembly module, export its entry points, add it to the build list in [Makefile](../Makefile), and initialize it from [kernel/entry.asm](../kernel/entry.asm).

## Adding a New System Call

### Step 1: Define the syscall number

In `include/macros.inc`, add your syscall number:

```asm
%define SYS_MY_SYSCALL      15      ; Next available number
```

### Step 2: Implement the handler

In `kernel/syscall.asm`, add your handler:

```asm
; SYS_MY_SYSCALL (15) - Description of what it does
; RDI = first argument
; RSI = second argument
; Returns: RAX = result
sys_my_syscall:
    push rbx
    push rcx
    
    ; Your implementation here
    mov rax, rdi        ; Example: return first argument
    
    pop rcx
    pop rbx
    ret
```

### Step 3: Add to syscall table

In `kernel/syscall.asm`, update the syscall table:

```asm
syscall_table:
    ; ... existing entries ...
    dq sys_my_syscall   ; 15 - my_syscall
    
SYSCALL_MAX equ 16      ; Update max
```

## Adding a New Driver

### Step 1: Create the driver file

Create `kernel/drivers/mydriver.asm`:

```asm
; ==============================================================================
; MicroKernel - My Driver
; kernel/drivers/mydriver.asm
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global mydriver_init
global mydriver_read
global mydriver_write

; ==============================================================================
; Driver Initialization
; ==============================================================================
section .text

mydriver_init:
    push rax
    
    ; Initialize hardware
    ; Configure I/O ports, memory-mapped regions, etc.
    
    pop rax
    ret

mydriver_read:
    ; RDI = buffer
    ; RSI = size
    ; Returns: RAX = bytes read
    
    ; Implementation
    xor rax, rax
    ret

mydriver_write:
    ; RDI = buffer
    ; RSI = size
    ; Returns: RAX = bytes written
    
    ; Implementation
    xor rax, rax
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

; Driver state variables

; ==============================================================================
; BSS Section
; ==============================================================================
section .bss

; Driver buffers
```

### Step 2: Add to Makefile

Update `Makefile`:

```makefile
KERNEL_SRCS = ... \
              $(DRIVERS)/mydriver.asm
```

### Step 3: Initialize in kernel entry

In `kernel/entry.asm`, add:

```asm
extern mydriver_init

; In kernel_main:
    call mydriver_init
```

## Adding a New Interrupt Handler

### Step 1: Create the handler

In your driver or a dedicated file:

```asm
; IRQ handler for your device
my_irq_handler:
    PUSH_ALL
    
    ; Handle the interrupt
    ; Read device status, process data, etc.
    
    ; Acknowledge interrupt
    ; For PIC:
    mov al, 0x20
    out 0x20, al        ; EOI to master
    ; out 0xA0, al      ; EOI to slave (if IRQ 8-15)
    
    POP_ALL
    iretq
```

### Step 2: Register the handler

In `kernel/idt.asm` initialization or your driver init:

```asm
    ; Register IRQ handler (e.g., IRQ 5 = INT 37)
    mov rdi, 37                     ; Vector number
    mov rsi, my_irq_handler
    mov rdx, IDT_INTERRUPT_GATE
    call idt_set_gate
```

### Step 3: Unmask the IRQ

```asm
    ; Unmask IRQ 5 on master PIC
    in al, 0x21
    and al, ~(1 << 5)   ; Clear bit 5
    out 0x21, al
```

## Adding a New Task Type

### Step 1: Create task entry point

```asm
section .text

my_task_entry:
    ; Task initialization
    
.loop:
    ; Task main loop
    
    ; Yield to other tasks
    mov rax, SYS_YIELD
    int 0x80
    
    jmp .loop
```

### Step 2: Create the task

```asm
    ; In initialization code:
    mov rdi, my_task_name
    mov rsi, 1                  ; Priority
    mov rdx, my_task_entry
    call task_create
```

## Memory Management Extensions

### Allocating Physical Memory

```asm
    ; Allocate a physical page
    call page_alloc
    test rax, rax
    jz .out_of_memory
    ; RAX = physical address of 4KB page
```

### Mapping Virtual Memory

```asm
    ; Map virtual to physical
    mov rdi, virtual_address
    mov rsi, physical_address
    mov rdx, PTE_PRESENT | PTE_WRITABLE | PTE_USER
    call page_map
```

### Using Kernel Heap

```asm
    ; Allocate memory
    mov rdi, 1024               ; Size in bytes
    call kmalloc
    test rax, rax
    jz .out_of_memory
    ; RAX = pointer to allocated memory
    
    ; Free memory
    mov rdi, rax
    call kfree
```

## IPC Extensions

### Creating a Channel

```asm
    ; Create IPC channel
    xor rdi, rdi                ; Flags
    call ipc_create_channel
    cmp rax, -1
    je .error
    ; RAX = channel ID
```

### Sending Messages

```asm
    ; Send message
    mov rdi, channel_id
    mov rsi, message_buffer
    mov rdx, message_size
    call ipc_send
```

### Receiving Messages

```asm
    ; Receive message (blocking)
    mov rdi, channel_id
    mov rsi, receive_buffer
    mov rdx, buffer_size
    xor rcx, rcx                ; Blocking
    call ipc_recv
    ; RAX = message size or error
```

## Best Practices

1. **Always preserve registers**: Use `push`/`pop` for any registers you modify
2. **Handle errors**: Check return values and handle failures gracefully
3. **Use the macros**: `PUSH_ALL`, `POP_ALL`, etc. are defined in `macros.inc`
4. **Comment your code**: Assembly is hard to read, make it clear
5. **Disable interrupts**: Use `cli`/`sti` around critical sections
6. **Test incrementally**: Build and test after each change

## Debugging Tips

### Using Serial Output

```asm
    ; Print debug message
    mov rdi, debug_message
    call serial_write_string
    
debug_message: db "Debug: reached here", 13, 10, 0
```

### Using QEMU Debug

Run with debugging:
```bash
make run-bios-debug
```

Then connect with GDB:
```bash
gdb -ex 'target remote localhost:1234' -ex 'symbol-file build/kernel.elf'
```

### Bochs Magic Breakpoint

Add to your code:
```asm
    xchg bx, bx     ; Bochs breakpoint
```

Then run in Bochs with debug enabled.
