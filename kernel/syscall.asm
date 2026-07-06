; ==============================================================================
; MicroKernel - System Call Interface
; kernel/syscall.asm
;
; Provides system call handling for user-space programs
; Uses both INT 0x80 (legacy) and SYSCALL/SYSRET (fast path)
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global syscall_init
global syscall_handler

; ==============================================================================
; External References
; ==============================================================================
extern task_exit
extern task_yield
extern task_sleep
extern get_current_pid
extern ipc_send
extern ipc_recv
extern page_alloc
extern page_map
extern page_unmap
extern kprint

; ==============================================================================
; System Call Initialization
; ==============================================================================
section .text

syscall_init:
    push rax
    push rcx
    push rdx

    ; Enable SYSCALL/SYSRET instructions via EFER
    mov ecx, MSR_EFER
    rdmsr
    or eax, EFER_SCE                ; System Call Enable
    wrmsr

    ; Set up STAR MSR (Syscall Target Address Register)
    ; Bits 47:32 = SYSRET CS/SS base (user)
    ; Bits 31:16 = SYSCALL CS/SS base (kernel)
    mov ecx, 0xC0000081             ; IA32_STAR
    xor eax, eax
    mov edx, 0x00180008             ; User: 0x18 (will use 0x1B/0x23), Kernel: 0x08
    wrmsr

    ; Set up LSTAR MSR (Long Mode SYSCALL Target)
    mov ecx, 0xC0000082             ; IA32_LSTAR
    mov rax, syscall_entry
    mov rdx, rax
    shr rdx, 32
    wrmsr

    ; Set up SFMASK MSR (SYSCALL Flag Mask)
    ; Clear IF and TF on syscall entry
    mov ecx, 0xC0000084             ; IA32_FMASK
    mov eax, 0x00000300             ; Mask IF (bit 9) and TF (bit 8)
    xor edx, edx
    wrmsr

    pop rdx
    pop rcx
    pop rax
    ret

; ==============================================================================
; Fast SYSCALL Entry Point
; Called via SYSCALL instruction
; RCX = return RIP
; R11 = saved RFLAGS
; RAX = syscall number
; RDI, RSI, RDX, R10, R8, R9 = arguments
; ==============================================================================
syscall_entry:
    ; Swap to kernel stack
    ; (For simplicity, we'll use the current stack with swapgs)
    
    ; Save user stack pointer
    mov [user_rsp], rsp
    
    ; Load kernel stack (simplified - should use per-CPU data)
    mov rsp, [kernel_syscall_stack]
    
    ; Save registers
    push rcx                        ; Return RIP
    push r11                        ; Saved RFLAGS
    PUSH_ALL

    ; Move R10 to RCX (syscall convention uses R10 instead of RCX)
    mov rcx, r10

    ; Call syscall dispatcher
    ; RAX = syscall number, RDI, RSI, RDX, RCX(R10), R8, R9 = args
    call syscall_dispatch

    ; Result is in RAX

    ; Restore registers (except RAX which has return value)
    add rsp, 8                      ; Skip saved RAX
    pop rbx
    pop rcx
    pop rdx
    pop rsi
    pop rdi
    pop rbp
    pop r8
    pop r9
    pop r10
    pop r11
    pop r12
    pop r13
    pop r14
    pop r15

    pop r11                         ; Restore RFLAGS
    pop rcx                         ; Restore return RIP

    ; Restore user stack
    mov rsp, [user_rsp]

    ; Return to user space
    o64 sysret

; ==============================================================================
; INT 0x80 Syscall Handler (called from IDT)
; RDI = pointer to saved register state
; ==============================================================================
syscall_handler:
    push rbp
    mov rbp, rsp
    push rbx
    push r12

    mov r12, rdi                    ; Save register state pointer

    ; Get syscall number and arguments from saved state
    ; Stack layout after PUSH_ALL:
    ; [rsp+0]:  r15
    ; [rsp+8]:  r14
    ; [rsp+16]: r13
    ; [rsp+24]: r12
    ; [rsp+32]: r11
    ; [rsp+40]: r10
    ; [rsp+48]: r9
    ; [rsp+56]: r8
    ; [rsp+64]: rbp
    ; [rsp+72]: rdi
    ; [rsp+80]: rsi
    ; [rsp+88]: rdx
    ; [rsp+96]: rcx
    ; [rsp+104]: rbx
    ; [rsp+112]: rax  <- syscall number

    mov rax, [r12 + 112]            ; Syscall number
    mov rdi, [r12 + 72]             ; Arg 1
    mov rsi, [r12 + 80]             ; Arg 2
    mov rdx, [r12 + 88]             ; Arg 3
    mov rcx, [r12 + 40]             ; Arg 4 (R10)
    mov r8, [r12 + 56]              ; Arg 5
    mov r9, [r12 + 48]              ; Arg 6

    ; Call dispatcher
    call syscall_dispatch

    ; Store return value in saved RAX
    mov [r12 + 112], rax

    pop r12
    pop rbx
    pop rbp
    ret

; ==============================================================================
; Syscall Dispatcher
; RAX = syscall number
; RDI, RSI, RDX, RCX, R8, R9 = arguments
; Returns: RAX = result
; ==============================================================================
syscall_dispatch:
    ; Validate syscall number
    cmp rax, SYSCALL_MAX
    jae .invalid

    ; Jump to handler via table
    lea rbx, [syscall_table]
    mov rax, [rbx + rax * 8]
    test rax, rax
    jz .invalid

    ; Call handler (arguments already in place)
    call rax
    ret

.invalid:
    mov rax, -1                     ; ENOSYS
    ret

; ==============================================================================
; System Call Implementations
; ==============================================================================

; SYS_EXIT (0) - Exit current task
; RDI = exit code
sys_exit:
    call task_exit
    ; Never returns
    ret

; SYS_WRITE (1) - Write to file descriptor
; RDI = fd, RSI = buffer, RDX = count
; Returns: bytes written or error
sys_write:
    push rbx
    push rcx

    ; For now, only support fd 1 (stdout) and 2 (stderr)
    cmp rdi, 1
    je .stdout
    cmp rdi, 2
    je .stdout

    mov rax, -9                     ; EBADF
    jmp .done

.stdout:
    ; Write to serial port
    mov rcx, rdx                    ; Count
    mov rbx, rsi                    ; Buffer

.write_loop:
    test rcx, rcx
    jz .write_done

    ; Wait for transmit ready
.wait:
    mov dx, COM1_LINE_STATUS
    in al, dx
    test al, 0x20
    jz .wait

    ; Send character
    mov al, [rbx]
    mov dx, COM1_DATA
    out dx, al

    inc rbx
    dec rcx
    jmp .write_loop

.write_done:
    mov rax, rdx                    ; Return bytes written

.done:
    pop rcx
    pop rbx
    ret

; SYS_READ (2) - Read from file descriptor
; RDI = fd, RSI = buffer, RDX = count
; Returns: bytes read or error
sys_read:
    ; For now, only support fd 0 (stdin) - simple polling
    cmp rdi, 0
    jne .invalid_fd

    push rbx
    push rcx

    mov rcx, rdx                    ; Count
    mov rbx, rsi                    ; Buffer
    xor rax, rax                    ; Bytes read

.read_loop:
    test rcx, rcx
    jz .read_done

    ; Check if data available
    mov dx, COM1_LINE_STATUS
    in al, dx
    test al, 0x01
    jz .read_done                   ; No data available

    ; Read character
    mov dx, COM1_DATA
    in al, dx
    mov [rbx], al

    inc rbx
    inc qword [rsp - 8]             ; Increment bytes read counter
    dec rcx
    jmp .read_loop

.read_done:
    mov rax, rdx
    sub rax, rcx                    ; Bytes actually read

    pop rcx
    pop rbx
    ret

.invalid_fd:
    mov rax, -9                     ; EBADF
    ret

; SYS_GETPID (8) - Get current process ID
; Returns: PID
sys_getpid:
    call get_current_pid
    ret

; SYS_SLEEP (9) - Sleep for ticks
; RDI = ticks
sys_sleep:
    call task_sleep
    xor rax, rax
    ret

; SYS_YIELD (10) - Yield CPU
sys_yield:
    call task_yield
    xor rax, rax
    ret

; SYS_SEND (11) - Send IPC message
; RDI = destination PID
; RSI = message buffer
; RDX = message size
sys_send:
    call ipc_send
    ret

; SYS_RECV (12) - Receive IPC message
; RDI = buffer
; RSI = max size
; RDX = flags (0 = block, 1 = non-blocking)
sys_recv:
    call ipc_recv
    ret

; SYS_MMAP (13) - Map memory
; RDI = address hint (0 = any)
; RSI = size
; RDX = flags
sys_mmap:
    push rbx
    push rcx
    push r12

    mov r12, rdi                    ; Address hint

    ; Calculate pages needed
    add rsi, PAGE_SIZE - 1
    shr rsi, 12                     ; Number of pages
    mov rcx, rsi

    ; Find address if hint is 0
    test r12, r12
    jnz .have_address
    mov r12, 0x400000               ; Default user space start

.have_address:
    ; Align address
    and r12, ~(PAGE_SIZE - 1)

.map_loop:
    test rcx, rcx
    jz .map_done

    ; Allocate physical page
    call page_alloc
    test rax, rax
    jz .map_fail

    ; Map page
    mov rdi, r12
    mov rsi, rax
    mov rdx, PTE_PRESENT | PTE_WRITABLE | PTE_USER
    push rcx
    call page_map
    pop rcx
    test rax, rax
    jnz .map_fail

    add r12, PAGE_SIZE
    dec rcx
    jmp .map_loop

.map_done:
    mov rax, r12                    ; Return end address
    jmp .done

.map_fail:
    mov rax, -12                    ; ENOMEM

.done:
    pop r12
    pop rcx
    pop rbx
    ret

; SYS_MUNMAP (14) - Unmap memory
; RDI = address
; RSI = size
sys_munmap:
    push rcx

    ; Calculate pages
    add rsi, PAGE_SIZE - 1
    shr rsi, 12
    mov rcx, rsi

    ; Align address
    and rdi, ~(PAGE_SIZE - 1)

.unmap_loop:
    test rcx, rcx
    jz .unmap_done

    push rcx
    push rdi
    call page_unmap
    pop rdi
    pop rcx

    add rdi, PAGE_SIZE
    dec rcx
    jmp .unmap_loop

.unmap_done:
    xor rax, rax
    pop rcx
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

; System call table
SYSCALL_MAX equ 15

syscall_table:
    dq sys_exit         ; 0  - exit
    dq sys_write        ; 1  - write
    dq sys_read         ; 2  - read
    dq 0                ; 3  - open (not implemented)
    dq 0                ; 4  - close (not implemented)
    dq 0                ; 5  - fork (not implemented)
    dq 0                ; 6  - exec (not implemented)
    dq 0                ; 7  - wait (not implemented)
    dq sys_getpid       ; 8  - getpid
    dq sys_sleep        ; 9  - sleep
    dq sys_yield        ; 10 - yield
    dq sys_send         ; 11 - send (IPC)
    dq sys_recv         ; 12 - recv (IPC)
    dq sys_mmap         ; 13 - mmap
    dq sys_munmap       ; 14 - munmap

; User/Kernel stack for syscall
user_rsp:               dq 0

; ==============================================================================
; BSS Section
; ==============================================================================
section .bss

align 16
kernel_syscall_stack_bottom:
    resb 4096
kernel_syscall_stack:
