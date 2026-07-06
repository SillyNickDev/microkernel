; ==============================================================================
; MicroKernel - POSIX Process Management
; kernel/posix/process.asm
;
; Unix-compatible process creation, execution, and management
; ==============================================================================

[BITS 64]

%include "include/macros.inc"
%include "include/posix.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global posix_fork
global posix_vfork
global posix_execve
global posix_exit
global posix_wait4
global posix_waitpid
global posix_getpid
global posix_getppid
global posix_getuid
global posix_getgid
global posix_geteuid
global posix_getegid
global posix_setuid
global posix_setgid
global posix_getpgid
global posix_setpgid
global posix_setsid
global posix_uname
global posix_times
global posix_getrusage

; ==============================================================================
; External References
; ==============================================================================
extern task_create
extern task_exit
extern task_list
extern task_count
extern get_current_task
extern get_current_pid
extern page_alloc
extern page_free
extern page_map
extern kmalloc
extern kfree
extern signal_init_task
extern get_process_fd_table
extern system_ticks

; ==============================================================================
; Extended Task Structure Fields
; ==============================================================================
TASK_EXT_PPID       equ 96
TASK_EXT_UID        equ 100
TASK_EXT_GID        equ 104
TASK_EXT_EUID       equ 108
TASK_EXT_EGID       equ 112
TASK_EXT_PGID       equ 116
TASK_EXT_SID        equ 120
TASK_EXT_EXIT_CODE  equ 124
TASK_EXT_CHILDREN   equ 128
TASK_EXT_SIBLING    equ 136
TASK_EXT_START_TIME equ 144
TASK_EXT_UTIME      equ 152
TASK_EXT_STIME      equ 160

; ==============================================================================
; Fork - Create Child Process
; ==============================================================================
section .text

posix_fork:
    push rbx
    push rcx
    push r12
    push r13
    push r14
    push r15
    push rbp
    mov rbp, rsp

    ; Get current (parent) task
    call get_current_task
    test rax, rax
    jz .error
    mov r12, rax

    ; Allocate child task
    call page_alloc
    test rax, rax
    jz .no_memory
    mov r13, rax

    ; Copy parent task to child
    mov rdi, r13
    mov rsi, r12
    mov rcx, 4096
    rep movsb

    ; Allocate new kernel stack
    call page_alloc
    test rax, rax
    jz .free_task
    mov [r13 + 72], rax

    ; Assign new PID
    mov eax, [next_pid]
    mov [r13 + 20], eax
    inc dword [next_pid]
    mov r14d, eax

    ; Set parent PID
    mov eax, [r12 + 20]
    mov [r13 + TASK_EXT_PPID], eax

    ; Copy page tables
    call page_alloc
    test rax, rax
    jz .free_stack
    mov [r13 + 8], rax

    mov rdi, rax
    mov rsi, [r12 + 8]
    mov rcx, 4096
    rep movsb

    ; Set child return value to 0
    mov rax, [r13 + 0]
    mov qword [rax + 112], 0

    ; Mark as ready
    mov dword [r13 + 16], 1

    ; Add to task list
    cli
    mov rax, [task_list]

.find_end:
    test rax, rax
    jz .add_first
    mov rbx, rax
    mov rax, [rax + 40]
    test rax, rax
    jnz .find_end

    mov [rbx + 40], r13
    mov [r13 + 48], rbx
    mov qword [r13 + 40], 0
    jmp .added

.add_first:
    mov [task_list], r13
    mov qword [r13 + 40], 0
    mov qword [r13 + 48], 0

.added:
    inc qword [task_count]
    sti

    mov eax, r14d
    jmp .done

.free_stack:
    mov rdi, [r13 + 72]
    call page_free

.free_task:
    mov rdi, r13
    call page_free

.no_memory:
    mov rax, -ENOMEM
    jmp .done

.error:
    mov rax, -EAGAIN

.done:
    mov rsp, rbp
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Vfork
; ==============================================================================
posix_vfork:
    jmp posix_fork

; ==============================================================================
; Execve
; ==============================================================================
posix_execve:
    mov rax, -ENOEXEC
    ret

; ==============================================================================
; Exit
; ==============================================================================
posix_exit:
    push rbx
    push r12

    mov r12, rdi

    call get_current_task
    test rax, rax
    jz .done
    mov rbx, rax

    mov [rbx + TASK_EXT_EXIT_CODE], r12d

    mov rdi, r12
    call task_exit

.done:
    pop r12
    pop rbx
    ret

; ==============================================================================
; Wait4
; ==============================================================================
posix_wait4:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx

    call get_current_task
    test rax, rax
    jz .error
    mov rbx, rax

.retry:
    mov rax, [rbx + TASK_EXT_CHILDREN]

.search:
    test rax, rax
    jz .no_zombie

    cmp r12, -1
    je .check_state
    cmp [rax + 20], r12d
    jne .next

.check_state:
    cmp dword [rax + 16], 3
    jne .next

    mov r12d, [rax + 20]

    test r13, r13
    jz .collected
    mov ecx, [rax + TASK_EXT_EXIT_CODE]
    shl ecx, 8
    mov [r13], ecx

.collected:
    mov eax, r12d
    jmp .done

.next:
    mov rax, [rax + TASK_EXT_SIBLING]
    jmp .search

.no_zombie:
    mov rax, [rbx + TASK_EXT_CHILDREN]
    test rax, rax
    jz .no_children

    test r14, WNOHANG
    jnz .would_block

    mov rdi, 100
    extern task_sleep
    call task_sleep
    jmp .retry

.would_block:
    xor eax, eax
    jmp .done

.no_children:
    mov rax, -ECHILD
    jmp .done

.error:
    mov rax, -EINVAL

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ==============================================================================
; Waitpid
; ==============================================================================
posix_waitpid:
    xor rcx, rcx
    jmp posix_wait4

; ==============================================================================
; Getpid
; ==============================================================================
posix_getpid:
    call get_current_pid
    ret

; ==============================================================================
; Getppid
; ==============================================================================
posix_getppid:
    call get_current_task
    test rax, rax
    jz .no_task
    mov eax, [rax + TASK_EXT_PPID]
    ret
.no_task:
    mov eax, 1
    ret

; ==============================================================================
; UID/GID Functions
; ==============================================================================
posix_getuid:
    call get_current_task
    test rax, rax
    jz .root
    mov eax, [rax + TASK_EXT_UID]
    ret
.root:
    xor eax, eax
    ret

posix_getgid:
    call get_current_task
    test rax, rax
    jz .root
    mov eax, [rax + TASK_EXT_GID]
    ret
.root:
    xor eax, eax
    ret

posix_geteuid:
    call get_current_task
    test rax, rax
    jz .root
    mov eax, [rax + TASK_EXT_EUID]
    ret
.root:
    xor eax, eax
    ret

posix_getegid:
    call get_current_task
    test rax, rax
    jz .root
    mov eax, [rax + TASK_EXT_EGID]
    ret
.root:
    xor eax, eax
    ret

posix_setuid:
    push rbx
    call get_current_task
    test rax, rax
    jz .error
    mov rbx, rax

    cmp dword [rbx + TASK_EXT_EUID], 0
    jne .not_root

    mov [rbx + TASK_EXT_UID], edi
    mov [rbx + TASK_EXT_EUID], edi
    xor eax, eax
    jmp .done

.not_root:
    cmp edi, [rbx + TASK_EXT_UID]
    jne .error
    mov [rbx + TASK_EXT_EUID], edi
    xor eax, eax
    jmp .done

.error:
    mov eax, -EPERM

.done:
    pop rbx
    ret

posix_setgid:
    push rbx
    call get_current_task
    test rax, rax
    jz .error
    mov rbx, rax

    cmp dword [rbx + TASK_EXT_EUID], 0
    jne .not_root

    mov [rbx + TASK_EXT_GID], edi
    mov [rbx + TASK_EXT_EGID], edi
    xor eax, eax
    jmp .done

.not_root:
    cmp edi, [rbx + TASK_EXT_GID]
    jne .error
    mov [rbx + TASK_EXT_EGID], edi
    xor eax, eax
    jmp .done

.error:
    mov eax, -EPERM

.done:
    pop rbx
    ret

; ==============================================================================
; Process Group Functions
; ==============================================================================
posix_getpgid:
    test rdi, rdi
    jnz .other
    call get_current_task
    test rax, rax
    jz .error
    mov eax, [rax + TASK_EXT_PGID]
    ret
.other:
    call find_task_by_pid
    test rax, rax
    jz .error
    mov eax, [rax + TASK_EXT_PGID]
    ret
.error:
    mov eax, -ESRCH
    ret

posix_setpgid:
    push rbx
    test rdi, rdi
    jnz .find
    call get_current_task
    jmp .have
.find:
    call find_task_by_pid
.have:
    test rax, rax
    jz .error
    mov rbx, rax

    test esi, esi
    jnz .set
    mov esi, [rbx + 20]
.set:
    mov [rbx + TASK_EXT_PGID], esi
    xor eax, eax
    jmp .done
.error:
    mov eax, -ESRCH
.done:
    pop rbx
    ret

posix_setsid:
    push rbx
    call get_current_task
    test rax, rax
    jz .error
    mov rbx, rax

    mov eax, [rbx + 20]
    cmp eax, [rbx + TASK_EXT_SID]
    je .already

    mov [rbx + TASK_EXT_SID], eax
    mov [rbx + TASK_EXT_PGID], eax
    ret

.already:
    mov eax, -EPERM
    jmp .done
.error:
    mov eax, -EPERM
.done:
    pop rbx
    ret

; ==============================================================================
; Uname
; ==============================================================================
posix_uname:
    push rdi
    push rsi
    push rcx

    mov rsi, uname_sysname
    mov rcx, 65
    rep movsb

    mov rsi, uname_nodename
    mov rcx, 65
    rep movsb

    mov rsi, uname_release
    mov rcx, 65
    rep movsb

    mov rsi, uname_version
    mov rcx, 65
    rep movsb

    mov rsi, uname_machine
    mov rcx, 65
    rep movsb

    mov rsi, uname_domain
    mov rcx, 65
    rep movsb

    xor eax, eax

    pop rcx
    pop rsi
    pop rdi
    ret

; ==============================================================================
; Times
; ==============================================================================
posix_times:
    push rbx
    call get_current_task
    test rax, rax
    jz .error
    mov rbx, rax

    mov rax, [rbx + TASK_EXT_UTIME]
    mov [rdi], rax
    mov rax, [rbx + TASK_EXT_STIME]
    mov [rdi + 8], rax
    mov qword [rdi + 16], 0
    mov qword [rdi + 24], 0

    mov rax, [system_ticks]
    jmp .done

.error:
    mov rax, -1
.done:
    pop rbx
    ret

; ==============================================================================
; Getrusage
; ==============================================================================
posix_getrusage:
    push rbx
    push rcx

    call get_current_task
    test rax, rax
    jz .error
    mov rbx, rax

    push rdi
    mov rdi, rsi
    mov rcx, 144
    xor al, al
    rep stosb
    pop rdi

    mov rax, [rbx + TASK_EXT_UTIME]
    mov [rsi], rax
    mov rax, [rbx + TASK_EXT_STIME]
    mov [rsi + 16], rax

    xor eax, eax
    jmp .done

.error:
    mov eax, -EINVAL
.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Find Task by PID
; ==============================================================================
find_task_by_pid:
    push rbx
    push rcx

    mov rbx, [task_list]
.loop:
    test rbx, rbx
    jz .not_found
    cmp [rbx + 20], edi
    je .found
    mov rbx, [rbx + 40]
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

next_pid:           dd 2

uname_sysname:
    db "MicroKernel", 0
    times 65 - 12 db 0

uname_nodename:
    db "localhost", 0
    times 65 - 10 db 0

uname_release:
    db "0.1.0", 0
    times 65 - 6 db 0

uname_version:
    db "#1 SMP", 0
    times 65 - 7 db 0

uname_machine:
    db "x86_64", 0
    times 65 - 7 db 0

uname_domain:
    db "(none)", 0
    times 65 - 7 db 0
