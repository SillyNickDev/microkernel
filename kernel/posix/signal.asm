; ==============================================================================
; MicroKernel - POSIX Signal Handling
; kernel/posix/signal.asm
;
; Unix-compatible signal delivery and handling
; ==============================================================================

[BITS 64]

%include "include/macros.inc"
%include "include/posix.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global signal_init
global signal_send
global signal_kill
global signal_sigaction
global signal_sigprocmask
global signal_sigpending
global signal_sigsuspend
global signal_deliver
global signal_return
global signal_check_pending

; ==============================================================================
; External References
; ==============================================================================
extern get_current_task
extern get_current_pid
extern task_wake
extern kmalloc
extern kfree

; ==============================================================================
; Signal Queue Entry Structure
; ==============================================================================
SIGQUEUE_NEXT       equ 0           ; Next entry in queue
SIGQUEUE_SIGNO      equ 8           ; Signal number
SIGQUEUE_INFO       equ 16          ; siginfo_t
SIGQUEUE_SIZE       equ 144         ; Total size

; ==============================================================================
; Per-Process Signal State (stored in task structure at offset 88)
; ==============================================================================
SIGSTATE_PENDING    equ 0           ; Pending signals bitmask (8 bytes)
SIGSTATE_BLOCKED    equ 8           ; Blocked signals bitmask (8 bytes)
SIGSTATE_ACTIONS    equ 16          ; Array of sigaction (NSIG * SIGACTION_SIZE)
SIGSTATE_QUEUE      equ 16 + (NSIG * SIGACTION_SIZE)  ; Signal queue head
SIGSTATE_SIZE       equ SIGSTATE_QUEUE + 8

; ==============================================================================
; Signal Initialization
; ==============================================================================
section .text

signal_init:
    push rax
    push rcx
    push rdi

    ; Initialize default signal dispositions
    ; Most signals have default action of terminate or ignore

    pop rdi
    pop rcx
    pop rax
    ret

; ==============================================================================
; Initialize Signal State for New Process
; RDI = task pointer
; ==============================================================================
global signal_init_task
signal_init_task:
    push rax
    push rbx
    push rcx
    push rdi

    mov rbx, rdi                    ; Task pointer

    ; Allocate signal state
    mov rdi, SIGSTATE_SIZE
    call kmalloc
    test rax, rax
    jz .done

    ; Store in task (offset 88)
    mov [rbx + 88], rax

    ; Clear pending and blocked masks
    mov qword [rax + SIGSTATE_PENDING], 0
    mov qword [rax + SIGSTATE_BLOCKED], 0

    ; Initialize signal actions to default
    lea rdi, [rax + SIGSTATE_ACTIONS]
    mov rcx, NSIG
.init_loop:
    mov qword [rdi + SIGACTION_HANDLER], SIG_DFL
    mov qword [rdi + SIGACTION_FLAGS], 0
    mov qword [rdi + SIGACTION_RESTORER], 0
    ; Clear mask
    push rcx
    push rdi
    lea rdi, [rdi + SIGACTION_MASK]
    mov rcx, 16                     ; 128 bits / 8
    xor rax, rax
    rep stosq
    pop rdi
    pop rcx
    add rdi, SIGACTION_SIZE
    dec rcx
    jnz .init_loop

    ; Clear queue
    mov rax, [rbx + 88]
    mov qword [rax + SIGSTATE_QUEUE], 0

.done:
    pop rdi
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Send Signal to Process
; RDI = pid
; RSI = signal number
; Returns: RAX = 0 on success, negative error on failure
; ==============================================================================
signal_send:
    push rbx
    push rcx
    push r12
    push r13

    mov r12, rdi                    ; PID
    mov r13, rsi                    ; Signal

    ; Validate signal number
    cmp r13, 0
    jle .invalid_signal
    cmp r13, NSIG
    jge .invalid_signal

    ; Special case: signal 0 just checks if process exists
    test r13, r13
    jz .check_process

    ; Find target process
    mov rdi, r12
    call find_task_by_pid
    test rax, rax
    jz .no_process
    mov rbx, rax

    ; Get signal state
    mov rcx, [rbx + 88]
    test rcx, rcx
    jz .no_state

    ; Check if signal is blocked
    mov rax, 1
    mov cl, r13b
    dec cl
    shl rax, cl
    test [rbx + 88], rax            ; Check blocked mask
    jnz .signal_blocked

    ; Set pending bit
    mov rax, [rbx + 88]
    mov rdx, 1
    mov cl, r13b
    dec cl
    shl rdx, cl
    or [rax + SIGSTATE_PENDING], rdx

    ; Check for default action
    mov rax, [rbx + 88]
    lea rax, [rax + SIGSTATE_ACTIONS]
    mov rcx, r13
    dec rcx
    imul rcx, SIGACTION_SIZE
    add rax, rcx
    mov rax, [rax + SIGACTION_HANDLER]

    ; Handle SIGKILL and SIGSTOP specially (cannot be caught/blocked)
    cmp r13, SIGKILL
    je .force_signal
    cmp r13, SIGSTOP
    je .force_signal

    ; If handler is SIG_IGN, ignore
    cmp rax, SIG_IGN
    je .ignored

    ; Wake process if sleeping
    mov rdi, rbx
    call task_wake

.force_signal:
    ; Wake process unconditionally for SIGKILL/SIGSTOP
    mov rdi, rbx
    call task_wake

.check_process:
    xor rax, rax                    ; Success
    jmp .done

.signal_blocked:
    ; Signal is blocked, add to queue
    xor rax, rax
    jmp .done

.ignored:
    xor rax, rax
    jmp .done

.invalid_signal:
    mov rax, -EINVAL
    jmp .done

.no_process:
    mov rax, -ESRCH
    jmp .done

.no_state:
    mov rax, -EINVAL

.done:
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Kill System Call
; RDI = pid
; RSI = signal
; Returns: RAX = 0 or negative error
; ==============================================================================
signal_kill:
    ; pid > 0: send to specific process
    ; pid = 0: send to process group
    ; pid = -1: send to all processes (except init)
    ; pid < -1: send to process group |pid|

    cmp rdi, 0
    jg .single_process
    je .process_group
    cmp rdi, -1
    je .all_processes
    jmp .negative_pgid

.single_process:
    call signal_send
    ret

.process_group:
    ; Send to all processes in current process group
    ; TODO: Implement process groups
    mov rax, -ESRCH
    ret

.all_processes:
    ; Send to all processes
    ; TODO: Implement broadcast
    mov rax, -ESRCH
    ret

.negative_pgid:
    ; Send to process group |pid|
    neg rdi
    ; TODO: Implement
    mov rax, -ESRCH
    ret

; ==============================================================================
; Sigaction System Call
; RDI = signal number
; RSI = new action (or NULL)
; RDX = old action (or NULL)
; Returns: RAX = 0 or negative error
; ==============================================================================
signal_sigaction:
    push rbx
    push rcx
    push r12
    push r13
    push r14

    mov r12, rdi                    ; Signal
    mov r13, rsi                    ; New action
    mov r14, rdx                    ; Old action

    ; Validate signal
    cmp r12, 0
    jle .invalid
    cmp r12, NSIG
    jge .invalid

    ; Cannot change SIGKILL or SIGSTOP
    cmp r12, SIGKILL
    je .invalid
    cmp r12, SIGSTOP
    je .invalid

    ; Get current task's signal state
    call get_current_task
    test rax, rax
    jz .no_task
    mov rbx, [rax + 88]
    test rbx, rbx
    jz .no_state

    ; Calculate action offset
    lea rcx, [rbx + SIGSTATE_ACTIONS]
    mov rax, r12
    dec rax
    imul rax, SIGACTION_SIZE
    add rcx, rax                    ; rcx = &actions[signo-1]

    ; Save old action if requested
    test r14, r14
    jz .no_old

    push rcx
    mov rdi, r14
    mov rsi, rcx
    mov rcx, SIGACTION_SIZE
    rep movsb
    pop rcx

.no_old:
    ; Set new action if provided
    test r13, r13
    jz .no_new

    mov rdi, rcx
    mov rsi, r13
    mov rcx, SIGACTION_SIZE
    rep movsb

.no_new:
    xor rax, rax
    jmp .done

.invalid:
    mov rax, -EINVAL
    jmp .done

.no_task:
.no_state:
    mov rax, -EINVAL

.done:
    pop r14
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Sigprocmask System Call
; RDI = how (SIG_BLOCK, SIG_UNBLOCK, SIG_SETMASK)
; RSI = new mask (or NULL)
; RDX = old mask (or NULL)
; Returns: RAX = 0 or negative error
; ==============================================================================
SIG_BLOCK           equ 0
SIG_UNBLOCK         equ 1
SIG_SETMASK         equ 2

signal_sigprocmask:
    push rbx
    push rcx
    push r12
    push r13
    push r14

    mov r12, rdi                    ; how
    mov r13, rsi                    ; new set
    mov r14, rdx                    ; old set

    ; Get signal state
    call get_current_task
    test rax, rax
    jz .no_task
    mov rbx, [rax + 88]
    test rbx, rbx
    jz .no_state

    ; Save old mask if requested
    test r14, r14
    jz .no_old
    mov rax, [rbx + SIGSTATE_BLOCKED]
    mov [r14], rax

.no_old:
    ; Apply new mask if provided
    test r13, r13
    jz .success

    mov rax, [r13]

    cmp r12, SIG_BLOCK
    je .do_block
    cmp r12, SIG_UNBLOCK
    je .do_unblock
    cmp r12, SIG_SETMASK
    je .do_setmask
    jmp .invalid

.do_block:
    or [rbx + SIGSTATE_BLOCKED], rax
    jmp .mask_done

.do_unblock:
    not rax
    and [rbx + SIGSTATE_BLOCKED], rax
    jmp .mask_done

.do_setmask:
    mov [rbx + SIGSTATE_BLOCKED], rax

.mask_done:
    ; Ensure SIGKILL and SIGSTOP are never blocked
    mov rax, [rbx + SIGSTATE_BLOCKED]
    and rax, ~((1 << (SIGKILL - 1)) | (1 << (SIGSTOP - 1)))
    mov [rbx + SIGSTATE_BLOCKED], rax

.success:
    xor rax, rax
    jmp .done

.invalid:
    mov rax, -EINVAL
    jmp .done

.no_task:
.no_state:
    mov rax, -EINVAL

.done:
    pop r14
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Check for Pending Signals
; Called before returning to user space
; Returns: RAX = signal number to deliver, or 0
; ==============================================================================
signal_check_pending:
    push rbx
    push rcx

    ; Get signal state
    call get_current_task
    test rax, rax
    jz .none
    mov rbx, [rax + 88]
    test rbx, rbx
    jz .none

    ; Get pending & ~blocked
    mov rax, [rbx + SIGSTATE_PENDING]
    mov rcx, [rbx + SIGSTATE_BLOCKED]
    not rcx
    and rax, rcx

    test rax, rax
    jz .none

    ; Find first set bit (lowest signal number)
    bsf rcx, rax
    inc rcx                         ; Signal numbers are 1-based

    ; Clear pending bit
    mov rax, 1
    mov cl, cl
    dec cl
    shl rax, cl
    not rax
    and [rbx + SIGSTATE_PENDING], rax

    ; Return signal number
    movzx eax, cl
    inc eax
    jmp .done

.none:
    xor rax, rax

.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Deliver Signal to Current Process
; RDI = signal number
; RSI = pointer to saved registers (for user space return)
; ==============================================================================
signal_deliver:
    push rbx
    push rcx
    push r12
    push r13

    mov r12, rdi                    ; Signal number
    mov r13, rsi                    ; Saved regs

    ; Get signal action
    call get_current_task
    test rax, rax
    jz .default_action
    mov rbx, [rax + 88]
    test rbx, rbx
    jz .default_action

    ; Get handler
    lea rcx, [rbx + SIGSTATE_ACTIONS]
    mov rax, r12
    dec rax
    imul rax, SIGACTION_SIZE
    add rcx, rax
    mov rax, [rcx + SIGACTION_HANDLER]

    ; Check handler type
    cmp rax, SIG_DFL
    je .default_action
    cmp rax, SIG_IGN
    je .ignored

    ; User handler - set up signal frame
    ; TODO: Implement proper signal frame for user space
    ; For now, just call the handler in kernel mode (unsafe but simple)
    
    mov rdi, r12                    ; Signal number as argument
    call rax

    jmp .done

.default_action:
    ; Apply default action based on signal
    cmp r12, SIGKILL
    je .terminate
    cmp r12, SIGTERM
    je .terminate
    cmp r12, SIGINT
    je .terminate
    cmp r12, SIGQUIT
    je .terminate
    cmp r12, SIGSEGV
    je .terminate
    cmp r12, SIGFPE
    je .terminate
    cmp r12, SIGILL
    je .terminate
    cmp r12, SIGBUS
    je .terminate
    cmp r12, SIGABRT
    je .terminate

    cmp r12, SIGSTOP
    je .stop
    cmp r12, SIGTSTP
    je .stop
    cmp r12, SIGTTIN
    je .stop
    cmp r12, SIGTTOU
    je .stop

    cmp r12, SIGCONT
    je .continue

    ; Default: ignore
    jmp .ignored

.terminate:
    ; Terminate the process
    mov rdi, 128
    add rdi, r12                    ; Exit code = 128 + signal
    extern task_exit
    call task_exit
    jmp .done

.stop:
    ; Stop the process
    ; TODO: Implement process stopping
    jmp .done

.continue:
    ; Continue the process
    ; TODO: Implement process continuing
    jmp .done

.ignored:
    ; Do nothing

.done:
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Signal Return (sigreturn)
; Called by user signal handler trampoline
; ==============================================================================
signal_return:
    ; Restore saved register state
    ; TODO: Implement proper signal return
    ret

; ==============================================================================
; Find Task by PID
; RDI = pid
; Returns: RAX = task pointer or 0
; ==============================================================================
find_task_by_pid:
    push rbx
    push rcx

    ; Get task list
    extern task_list
    mov rbx, [task_list]

.loop:
    test rbx, rbx
    jz .not_found

    ; Check PID (at offset 20 in task struct)
    cmp [rbx + 20], edi
    je .found

    ; Next task
    mov rbx, [rbx + 40]             ; TASK_NEXT
    jmp .loop

.found:
    mov rax, rbx
    jmp .done

.not_found:
    xor rax, rax

.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

; Default signal names for debugging
signal_names:
    dq sig_name_0,  sig_name_1,  sig_name_2,  sig_name_3
    dq sig_name_4,  sig_name_5,  sig_name_6,  sig_name_7
    dq sig_name_8,  sig_name_9,  sig_name_10, sig_name_11
    dq sig_name_12, sig_name_13, sig_name_14, sig_name_15
    dq sig_name_16, sig_name_17, sig_name_18, sig_name_19
    dq sig_name_20, sig_name_21, sig_name_22, sig_name_23
    dq sig_name_24, sig_name_25, sig_name_26, sig_name_27
    dq sig_name_28, sig_name_29, sig_name_30, sig_name_31

sig_name_0:  db "Signal 0", 0
sig_name_1:  db "SIGHUP", 0
sig_name_2:  db "SIGINT", 0
sig_name_3:  db "SIGQUIT", 0
sig_name_4:  db "SIGILL", 0
sig_name_5:  db "SIGTRAP", 0
sig_name_6:  db "SIGABRT", 0
sig_name_7:  db "SIGBUS", 0
sig_name_8:  db "SIGFPE", 0
sig_name_9:  db "SIGKILL", 0
sig_name_10: db "SIGUSR1", 0
sig_name_11: db "SIGSEGV", 0
sig_name_12: db "SIGUSR2", 0
sig_name_13: db "SIGPIPE", 0
sig_name_14: db "SIGALRM", 0
sig_name_15: db "SIGTERM", 0
sig_name_16: db "SIGSTKFLT", 0
sig_name_17: db "SIGCHLD", 0
sig_name_18: db "SIGCONT", 0
sig_name_19: db "SIGSTOP", 0
sig_name_20: db "SIGTSTP", 0
sig_name_21: db "SIGTTIN", 0
sig_name_22: db "SIGTTOU", 0
sig_name_23: db "SIGURG", 0
sig_name_24: db "SIGXCPU", 0
sig_name_25: db "SIGXFSZ", 0
sig_name_26: db "SIGVTALRM", 0
sig_name_27: db "SIGPROF", 0
sig_name_28: db "SIGWINCH", 0
sig_name_29: db "SIGIO", 0
sig_name_30: db "SIGPWR", 0
sig_name_31: db "SIGSYS", 0
