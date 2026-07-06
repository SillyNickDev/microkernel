; ==============================================================================
; MicroKernel - Task Scheduler
; kernel/scheduler.asm
;
; Preemptive round-robin scheduler with priority support
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global scheduler_init
global scheduler_tick
global task_create
global task_exit
global task_yield
global task_sleep
global task_wake
global get_current_task
global get_current_pid
global task_list
global task_count
global system_ticks

; ==============================================================================
; External References
; ==============================================================================
extern page_alloc
extern tss_set_rsp0
extern enable_interrupts

; ==============================================================================
; Task Structure Offsets
; ==============================================================================
TASK_RSP            equ 0           ; Saved stack pointer
TASK_CR3            equ 8           ; Page table
TASK_STATE          equ 16          ; Task state
TASK_PID            equ 20          ; Process ID
TASK_PRIORITY       equ 24          ; Priority (0=highest)
TASK_TICKS          equ 28          ; Remaining time slice
TASK_SLEEP_UNTIL    equ 32          ; Wake time for sleeping tasks
TASK_NEXT           equ 40          ; Next task in list
TASK_PREV           equ 48          ; Previous task in list
TASK_NAME           equ 56          ; Task name (16 bytes)
TASK_KERNEL_STACK   equ 72          ; Kernel stack base
TASK_SIZE           equ 80          ; Total task structure size

; Default time slice (in ticks)
DEFAULT_TICKS       equ 10

; ==============================================================================
; Scheduler Initialization
; ==============================================================================
section .text

scheduler_init:
    push rbx
    push rcx

    ; Create idle task (PID 0)
    mov rdi, idle_task_name
    xor rsi, rsi                    ; Priority 0
    mov rdx, idle_task_entry
    call task_create

    ; Set as current task
    mov [current_task], rax
    mov qword [task_count], 1

    ; Initialize system tick counter
    mov qword [system_ticks], 0

    ; Initialize PIT for ~100Hz
    call pit_init

    ; Enable interrupts
    call enable_interrupts

    pop rcx
    pop rbx
    ret

; ==============================================================================
; PIT Initialization (100Hz timer)
; ==============================================================================
pit_init:
    ; Set PIT to mode 3 (square wave), channel 0
    mov al, 0x36                    ; Channel 0, lobyte/hibyte, mode 3
    out 0x43, al

    ; Set divisor for ~100Hz (1193182 / 11932 ≈ 100Hz)
    mov ax, 11932
    out 0x40, al                    ; Low byte
    mov al, ah
    out 0x40, al                    ; High byte

    ret

; ==============================================================================
; Scheduler Tick (called from timer interrupt)
; ==============================================================================
scheduler_tick:
    push rax
    push rbx
    push rcx
    push rdx

    ; Increment system ticks
    inc qword [system_ticks]

    ; Check if we need to wake sleeping tasks
    call wake_sleeping_tasks

    ; Get current task
    mov rax, [current_task]
    test rax, rax
    jz .done

    ; Decrement time slice
    dec dword [rax + TASK_TICKS]
    jnz .done

    ; Time slice expired, schedule next task
    call schedule

.done:
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Schedule Next Task
; ==============================================================================
schedule:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi

    ; Get current task
    mov rax, [current_task]
    test rax, rax
    jz .no_current

    ; Save current context if task is still running
    cmp dword [rax + TASK_STATE], TASK_RUNNING
    jne .find_next

    ; Mark as ready
    mov dword [rax + TASK_STATE], TASK_READY

.find_next:
    ; Find next ready task (round-robin)
    mov rbx, rax                    ; Start from current
    mov rcx, [task_count]           ; Max iterations

.search_loop:
    ; Move to next task
    mov rbx, [rbx + TASK_NEXT]
    test rbx, rbx
    jz .wrap_around

    ; Check if task is ready
    cmp dword [rbx + TASK_STATE], TASK_READY
    je .found_task

    dec rcx
    jnz .search_loop

    ; No ready task found, use idle
    mov rbx, [task_list]
    jmp .switch

.wrap_around:
    mov rbx, [task_list]
    jmp .search_loop

.no_current:
    mov rbx, [task_list]

.found_task:
.switch:
    ; Same task? Don't switch
    cmp rbx, [current_task]
    je .done

    ; Save current task's stack pointer
    mov rax, [current_task]
    test rax, rax
    jz .load_new
    mov [rax + TASK_RSP], rsp

.load_new:
    ; Switch to new task
    mov [current_task], rbx

    ; Mark as running
    mov dword [rbx + TASK_STATE], TASK_RUNNING

    ; Reset time slice
    mov dword [rbx + TASK_TICKS], DEFAULT_TICKS

    ; Load page table
    mov rax, [rbx + TASK_CR3]
    mov cr3, rax

    ; Update TSS RSP0 for ring transitions
    mov rdi, [rbx + TASK_KERNEL_STACK]
    add rdi, PAGE_SIZE              ; Top of kernel stack
    call tss_set_rsp0

    ; Load new stack pointer
    mov rsp, [rbx + TASK_RSP]

.done:
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Create New Task
; RDI = task name (pointer to string)
; RSI = priority (0 = highest)
; RDX = entry point
; Returns: RAX = task structure pointer, or 0 on failure
; ==============================================================================
task_create:
    push rbx
    push rcx
    push r12
    push r13
    push r14

    mov r12, rdi                    ; Save name
    mov r13, rsi                    ; Save priority
    mov r14, rdx                    ; Save entry point

    ; Allocate task structure
    call page_alloc
    test rax, rax
    jz .fail
    mov rbx, rax                    ; Task structure

    ; Allocate kernel stack
    call page_alloc
    test rax, rax
    jz .fail
    mov [rbx + TASK_KERNEL_STACK], rax

    ; Initialize task structure
    mov dword [rbx + TASK_STATE], TASK_READY
    mov eax, [next_pid]
    mov [rbx + TASK_PID], eax
    inc dword [next_pid]
    mov [rbx + TASK_PRIORITY], r13d
    mov dword [rbx + TASK_TICKS], DEFAULT_TICKS
    mov qword [rbx + TASK_SLEEP_UNTIL], 0

    ; Copy task name
    lea rdi, [rbx + TASK_NAME]
    mov rsi, r12
    mov rcx, 15
.copy_name:
    lodsb
    stosb
    test al, al
    jz .name_done
    dec rcx
    jnz .copy_name
.name_done:
    mov byte [rdi], 0               ; Null terminate

    ; Use current page table (kernel space)
    mov rax, cr3
    mov [rbx + TASK_CR3], rax

    ; Set up initial stack frame
    mov rax, [rbx + TASK_KERNEL_STACK]
    add rax, PAGE_SIZE              ; Top of stack
    sub rax, 8                      ; Space for return address

    ; Push initial register state for iretq
    sub rax, 8
    mov qword [rax], 0x10           ; SS
    sub rax, 8
    lea rcx, [rbx + TASK_KERNEL_STACK]
    add rcx, PAGE_SIZE - 64
    mov [rax], rcx                  ; RSP
    sub rax, 8
    mov qword [rax], 0x202          ; RFLAGS (IF=1)
    sub rax, 8
    mov qword [rax], 0x08           ; CS
    sub rax, 8
    mov [rax], r14                  ; RIP (entry point)

    ; Space for PUSH_ALL registers
    sub rax, 15 * 8

    ; Save stack pointer
    mov [rbx + TASK_RSP], rax

    ; Add to task list
    cli
    mov rax, [task_list]
    test rax, rax
    jz .first_task

    ; Find end of list
    mov rcx, rax
.find_end:
    mov rdx, [rcx + TASK_NEXT]
    test rdx, rdx
    jz .add_here
    mov rcx, rdx
    jmp .find_end

.add_here:
    mov [rcx + TASK_NEXT], rbx
    mov [rbx + TASK_PREV], rcx
    mov qword [rbx + TASK_NEXT], 0
    jmp .added

.first_task:
    mov [task_list], rbx
    mov qword [rbx + TASK_NEXT], 0
    mov qword [rbx + TASK_PREV], 0

.added:
    inc qword [task_count]
    sti

    mov rax, rbx                    ; Return task pointer
    jmp .done

.fail:
    xor rax, rax

.done:
    pop r14
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Exit Current Task
; RDI = exit code
; ==============================================================================
task_exit:
    cli

    ; Get current task
    mov rax, [current_task]
    test rax, rax
    jz .halt

    ; Mark as zombie
    mov dword [rax + TASK_STATE], TASK_ZOMBIE

    ; Remove from task list
    mov rbx, [rax + TASK_PREV]
    mov rcx, [rax + TASK_NEXT]

    test rbx, rbx
    jz .update_head
    mov [rbx + TASK_NEXT], rcx
    jmp .update_next
.update_head:
    mov [task_list], rcx
.update_next:
    test rcx, rcx
    jz .removed
    mov [rcx + TASK_PREV], rbx
.removed:

    dec qword [task_count]

    ; Schedule next task
    call schedule

    ; Should never reach here
.halt:
    sti
    hlt
    jmp .halt

; ==============================================================================
; Yield CPU to Next Task
; ==============================================================================
task_yield:
    ; Reset time slice to 0 to force reschedule
    mov rax, [current_task]
    test rax, rax
    jz .done

    mov dword [rax + TASK_TICKS], 0

    ; Trigger scheduler
    int 0x20                        ; Timer interrupt

.done:
    ret

; ==============================================================================
; Sleep for Specified Ticks
; RDI = ticks to sleep
; ==============================================================================
task_sleep:
    push rax
    push rbx

    ; Get current task
    mov rax, [current_task]
    test rax, rax
    jz .done

    ; Calculate wake time
    mov rbx, [system_ticks]
    add rbx, rdi
    mov [rax + TASK_SLEEP_UNTIL], rbx

    ; Mark as blocked
    mov dword [rax + TASK_STATE], TASK_BLOCKED

    ; Yield
    call task_yield

.done:
    pop rbx
    pop rax
    ret

; ==============================================================================
; Wake Sleeping Tasks
; ==============================================================================
wake_sleeping_tasks:
    push rax
    push rbx
    push rcx

    mov rax, [task_list]

.loop:
    test rax, rax
    jz .done

    ; Check if blocked and sleep time expired
    cmp dword [rax + TASK_STATE], TASK_BLOCKED
    jne .next

    mov rbx, [rax + TASK_SLEEP_UNTIL]
    test rbx, rbx
    jz .next

    cmp rbx, [system_ticks]
    ja .next

    ; Wake up task
    mov dword [rax + TASK_STATE], TASK_READY
    mov qword [rax + TASK_SLEEP_UNTIL], 0

.next:
    mov rax, [rax + TASK_NEXT]
    jmp .loop

.done:
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Wake Specific Task
; RDI = task pointer
; ==============================================================================
task_wake:
    push rax

    mov rax, rdi
    test rax, rax
    jz .done

    cmp dword [rax + TASK_STATE], TASK_BLOCKED
    jne .done

    mov dword [rax + TASK_STATE], TASK_READY
    mov qword [rax + TASK_SLEEP_UNTIL], 0

.done:
    pop rax
    ret

; ==============================================================================
; Get Current Task Pointer
; Returns: RAX = current task
; ==============================================================================
get_current_task:
    mov rax, [current_task]
    ret

; ==============================================================================
; Get Current PID
; Returns: EAX = current PID
; ==============================================================================
get_current_pid:
    mov rax, [current_task]
    test rax, rax
    jz .zero
    mov eax, [rax + TASK_PID]
    ret
.zero:
    xor eax, eax
    ret

; ==============================================================================
; Idle Task Entry Point
; ==============================================================================
idle_task_entry:
    sti
.loop:
    hlt
    jmp .loop

; ==============================================================================
; Data Section
; ==============================================================================
section .data

current_task:       dq 0
task_list:          dq 0
task_count:         dq 0
next_pid:           dd 0
system_ticks:       dq 0

idle_task_name:     db "idle", 0
