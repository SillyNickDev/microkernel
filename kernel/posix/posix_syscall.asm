; ==============================================================================
; MicroKernel - POSIX System Call Dispatcher
; kernel/posix/posix_syscall.asm
;
; Maps Linux x86_64 syscall numbers to POSIX-compliant implementations
; Provides backwards compatibility with Unix-like systems
; ==============================================================================

[BITS 64]

%include "include/macros.inc"
%include "include/posix.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global posix_syscall_init
global posix_syscall_dispatch

; ==============================================================================
; External References - VFS
; ==============================================================================
extern vfs_init
extern vfs_open
extern vfs_close
extern vfs_read
extern vfs_write
extern vfs_lseek
extern vfs_stat
extern vfs_fstat
extern vfs_dup
extern vfs_dup2
extern vfs_pipe
extern vfs_ioctl
extern vfs_fcntl

; ==============================================================================
; External References - Process
; ==============================================================================
extern posix_fork
extern posix_vfork
extern posix_execve
extern posix_exit
extern posix_wait4
extern posix_waitpid
extern posix_getpid
extern posix_getppid
extern posix_getuid
extern posix_getgid
extern posix_geteuid
extern posix_getegid
extern posix_setuid
extern posix_setgid
extern posix_getpgid
extern posix_setpgid
extern posix_setsid
extern posix_uname
extern posix_times
extern posix_getrusage

; ==============================================================================
; External References - Signals
; ==============================================================================
extern signal_init
extern signal_kill
extern signal_sigaction
extern signal_sigprocmask

; ==============================================================================
; External References - Memory
; ==============================================================================
extern page_alloc
extern page_map
extern page_unmap

; ==============================================================================
; External References - Time
; ==============================================================================
extern posix_nanosleep
extern posix_clock_gettime

; ==============================================================================
; External References - Other
; ==============================================================================
extern task_yield
extern task_sleep

; ==============================================================================
; POSIX Syscall Initialization
; ==============================================================================
section .text

posix_syscall_init:
    push rax

    ; Initialize VFS
    call vfs_init

    ; Initialize signal handling
    call signal_init

    pop rax
    ret

; ==============================================================================
; POSIX Syscall Dispatcher
; Called with Linux x86_64 syscall ABI:
; RAX = syscall number
; RDI, RSI, RDX, R10, R8, R9 = arguments
; Returns: RAX = result
; ==============================================================================
posix_syscall_dispatch:
    ; Validate syscall number
    cmp rax, POSIX_SYSCALL_MAX
    jae .invalid

    ; Look up handler
    lea r11, [posix_syscall_table]
    mov rax, [r11 + rax * 8]
    test rax, rax
    jz .not_implemented

    ; R10 -> RCX (Linux uses R10 where SysV ABI uses RCX)
    mov rcx, r10

    ; Call handler
    call rax
    ret

.invalid:
.not_implemented:
    mov rax, -ENOSYS
    ret

; ==============================================================================
; Syscall Wrappers for Argument Adaptation
; ==============================================================================

; sys_read(fd, buf, count)
sys_read_wrapper:
    jmp vfs_read

; sys_write(fd, buf, count)
sys_write_wrapper:
    jmp vfs_write

; sys_open(pathname, flags, mode)
sys_open_wrapper:
    jmp vfs_open

; sys_close(fd)
sys_close_wrapper:
    jmp vfs_close

; sys_stat(pathname, statbuf)
sys_stat_wrapper:
    jmp vfs_stat

; sys_fstat(fd, statbuf)
sys_fstat_wrapper:
    jmp vfs_fstat

; sys_lseek(fd, offset, whence)
sys_lseek_wrapper:
    jmp vfs_lseek

; sys_mmap(addr, length, prot, flags, fd, offset)
sys_mmap_wrapper:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                    ; addr
    mov r13, rsi                    ; length
    mov r14, rdx                    ; prot
    mov r15, r10                    ; flags

    ; Check for anonymous mapping
    test r15, MAP_ANONYMOUS
    jz .file_mapping

    ; Anonymous mapping - allocate pages
    mov rax, r13
    add rax, PAGE_SIZE - 1
    shr rax, 12                     ; Number of pages
    mov rbx, rax

    ; Find address if not specified
    test r12, r12
    jnz .have_addr
    mov r12, 0x400000               ; Default user address

.have_addr:
    ; Align address
    and r12, ~(PAGE_SIZE - 1)

.alloc_loop:
    test rbx, rbx
    jz .done

    ; Allocate physical page
    call page_alloc
    test rax, rax
    jz .no_mem

    ; Map page
    mov rdi, r12
    mov rsi, rax

    ; Convert prot to PTE flags
    mov rdx, PTE_PRESENT | PTE_USER
    test r14, PROT_WRITE
    jz .no_write
    or rdx, PTE_WRITABLE
.no_write:

    push rbx
    call page_map
    pop rbx

    add r12, PAGE_SIZE
    dec rbx
    jmp .alloc_loop

.done:
    ; Return mapped address
    mov rax, r12
    sub rax, r13                    ; Start of mapping
    jmp .exit

.file_mapping:
    ; File mapping not fully implemented
    mov rax, -ENOSYS
    jmp .exit

.no_mem:
    mov rax, -ENOMEM

.exit:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; sys_munmap(addr, length)
sys_munmap_wrapper:
    push rbx
    push rcx

    ; Calculate pages
    add rsi, PAGE_SIZE - 1
    shr rsi, 12
    mov rcx, rsi

    ; Align address
    and rdi, ~(PAGE_SIZE - 1)

.unmap_loop:
    test rcx, rcx
    jz .done

    push rcx
    push rdi
    call page_unmap
    pop rdi
    pop rcx

    add rdi, PAGE_SIZE
    dec rcx
    jmp .unmap_loop

.done:
    xor rax, rax
    pop rcx
    pop rbx
    ret

; sys_brk(addr)
sys_brk_wrapper:
    push rbx

    ; Get current task
    extern get_current_task
    call get_current_task
    test rax, rax
    jz .error
    mov rbx, rax

    ; Get current brk
    mov rax, [rbx + 168]            ; TASK_EXT_BRK (placeholder offset)
    
    ; If addr is 0, just return current brk
    test rdi, rdi
    jz .done

    ; Set new brk
    mov [rbx + 168], rdi
    mov rax, rdi

.done:
    pop rbx
    ret

.error:
    mov rax, -ENOMEM
    pop rbx
    ret

; sys_ioctl(fd, request, arg)
sys_ioctl_wrapper:
    jmp vfs_ioctl

; sys_pipe(pipefd)
sys_pipe_wrapper:
    jmp vfs_pipe

; sys_dup(oldfd)
sys_dup_wrapper:
    jmp vfs_dup

; sys_dup2(oldfd, newfd)
sys_dup2_wrapper:
    jmp vfs_dup2

; sys_nanosleep(req, rem)
sys_nanosleep_wrapper:
    push rbx

    ; Get seconds and nanoseconds
    mov rax, [rdi]                  ; seconds
    mov rbx, [rdi + 8]              ; nanoseconds

    ; Convert to ticks (assuming 100 Hz)
    imul rax, 100
    mov rcx, rbx
    mov rbx, 10000000               ; 10^7 ns per tick at 100 Hz
    xor rdx, rdx
    div rbx
    add rax, rcx

    ; Minimum 1 tick
    test rax, rax
    jnz .sleep
    mov rax, 1

.sleep:
    mov rdi, rax
    call task_sleep

    xor rax, rax
    pop rbx
    ret

; sys_getpid()
sys_getpid_wrapper:
    jmp posix_getpid

; sys_fork()
sys_fork_wrapper:
    jmp posix_fork

; sys_vfork()
sys_vfork_wrapper:
    jmp posix_vfork

; sys_execve(pathname, argv, envp)
sys_execve_wrapper:
    jmp posix_execve

; sys_exit(status)
sys_exit_wrapper:
    jmp posix_exit

; sys_wait4(pid, status, options, rusage)
sys_wait4_wrapper:
    jmp posix_wait4

; sys_kill(pid, sig)
sys_kill_wrapper:
    jmp signal_kill

; sys_uname(buf)
sys_uname_wrapper:
    jmp posix_uname

; sys_fcntl(fd, cmd, arg)
sys_fcntl_wrapper:
    jmp vfs_fcntl

; sys_getcwd(buf, size)
sys_getcwd_wrapper:
    push rbx
    push rcx

    ; Get current task
    call get_current_task
    test rax, rax
    jz .error
    mov rbx, rax

    ; Get CWD string (placeholder - return "/")
    mov byte [rdi], '/'
    mov byte [rdi + 1], 0
    mov rax, rdi
    jmp .done

.error:
    mov rax, -ENOENT

.done:
    pop rcx
    pop rbx
    ret

; sys_chdir(path)
sys_chdir_wrapper:
    ; Simplified - just return success
    xor rax, rax
    ret

; sys_getuid()
sys_getuid_wrapper:
    jmp posix_getuid

; sys_getgid()
sys_getgid_wrapper:
    jmp posix_getgid

; sys_setuid(uid)
sys_setuid_wrapper:
    jmp posix_setuid

; sys_setgid(gid)
sys_setgid_wrapper:
    jmp posix_setgid

; sys_geteuid()
sys_geteuid_wrapper:
    jmp posix_geteuid

; sys_getegid()
sys_getegid_wrapper:
    jmp posix_getegid

; sys_setpgid(pid, pgid)
sys_setpgid_wrapper:
    jmp posix_setpgid

; sys_getppid()
sys_getppid_wrapper:
    jmp posix_getppid

; sys_setsid()
sys_setsid_wrapper:
    jmp posix_setsid

; sys_sigaction(sig, act, oldact)
sys_sigaction_wrapper:
    jmp signal_sigaction

; sys_sigprocmask(how, set, oldset)
sys_sigprocmask_wrapper:
    jmp signal_sigprocmask

; sys_getrusage(who, usage)
sys_getrusage_wrapper:
    jmp posix_getrusage

; sys_times(buf)
sys_times_wrapper:
    jmp posix_times

; sys_sched_yield()
sys_sched_yield_wrapper:
    call task_yield
    xor rax, rax
    ret

; sys_clock_gettime(clk_id, tp)
sys_clock_gettime_wrapper:
    push rbx

    ; Get system ticks
    extern system_ticks
    mov rax, [system_ticks]

    ; Convert to timespec (assuming 100 Hz)
    xor rdx, rdx
    mov rbx, 100
    div rbx                         ; RAX = seconds, RDX = remainder

    mov [rsi], rax                  ; tv_sec

    ; Convert remainder to nanoseconds
    imul rdx, 10000000              ; 10^7 ns per tick
    mov [rsi + 8], rdx              ; tv_nsec

    xor rax, rax
    pop rbx
    ret

; sys_access(pathname, mode)
sys_access_wrapper:
    ; Simplified - check if file exists via stat
    push rsi
    sub rsp, STAT_SIZE_TOTAL

    mov rsi, rsp
    call vfs_stat

    add rsp, STAT_SIZE_TOTAL
    pop rsi

    ; Return stat result (0 if exists, error if not)
    ret

; sys_umask(mask)
sys_umask_wrapper:
    push rbx

    call get_current_task
    test rax, rax
    jz .error
    mov rbx, rax

    ; Get old umask
    mov eax, [rbx + 176]            ; TASK_EXT_UMASK offset

    ; Set new umask
    mov [rbx + 176], edi

    ; Return old umask
    jmp .done

.error:
    mov eax, 022                    ; Default umask

.done:
    pop rbx
    ret

; ==============================================================================
; Syscall Table (Linux x86_64 compatible)
; ==============================================================================
section .data

POSIX_SYSCALL_MAX equ 300

align 8
posix_syscall_table:
    dq sys_read_wrapper             ; 0   - read
    dq sys_write_wrapper            ; 1   - write
    dq sys_open_wrapper             ; 2   - open
    dq sys_close_wrapper            ; 3   - close
    dq sys_stat_wrapper             ; 4   - stat
    dq sys_fstat_wrapper            ; 5   - fstat
    dq sys_stat_wrapper             ; 6   - lstat (alias to stat)
    dq 0                            ; 7   - poll
    dq sys_lseek_wrapper            ; 8   - lseek
    dq sys_mmap_wrapper             ; 9   - mmap
    dq 0                            ; 10  - mprotect
    dq sys_munmap_wrapper           ; 11  - munmap
    dq sys_brk_wrapper              ; 12  - brk
    dq sys_sigaction_wrapper        ; 13  - rt_sigaction
    dq sys_sigprocmask_wrapper      ; 14  - rt_sigprocmask
    dq 0                            ; 15  - rt_sigreturn
    dq sys_ioctl_wrapper            ; 16  - ioctl
    dq 0                            ; 17  - pread64
    dq 0                            ; 18  - pwrite64
    dq 0                            ; 19  - readv
    dq 0                            ; 20  - writev
    dq sys_access_wrapper           ; 21  - access
    dq sys_pipe_wrapper             ; 22  - pipe
    dq 0                            ; 23  - select
    dq sys_sched_yield_wrapper      ; 24  - sched_yield
    dq 0                            ; 25  - mremap
    dq 0                            ; 26  - msync
    dq 0                            ; 27  - mincore
    dq 0                            ; 28  - madvise
    dq 0                            ; 29  - shmget
    dq 0                            ; 30  - shmat
    dq 0                            ; 31  - shmctl
    dq sys_dup_wrapper              ; 32  - dup
    dq sys_dup2_wrapper             ; 33  - dup2
    dq 0                            ; 34  - pause
    dq sys_nanosleep_wrapper        ; 35  - nanosleep
    dq 0                            ; 36  - getitimer
    dq 0                            ; 37  - alarm
    dq 0                            ; 38  - setitimer
    dq sys_getpid_wrapper           ; 39  - getpid
    dq 0                            ; 40  - sendfile
    dq 0                            ; 41  - socket
    dq 0                            ; 42  - connect
    dq 0                            ; 43  - accept
    dq 0                            ; 44  - sendto
    dq 0                            ; 45  - recvfrom
    dq 0                            ; 46  - sendmsg
    dq 0                            ; 47  - recvmsg
    dq 0                            ; 48  - shutdown
    dq 0                            ; 49  - bind
    dq 0                            ; 50  - listen
    dq 0                            ; 51  - getsockname
    dq 0                            ; 52  - getpeername
    dq 0                            ; 53  - socketpair
    dq 0                            ; 54  - setsockopt
    dq 0                            ; 55  - getsockopt
    dq 0                            ; 56  - clone
    dq sys_fork_wrapper             ; 57  - fork
    dq sys_vfork_wrapper            ; 58  - vfork
    dq sys_execve_wrapper           ; 59  - execve
    dq sys_exit_wrapper             ; 60  - exit
    dq sys_wait4_wrapper            ; 61  - wait4
    dq sys_kill_wrapper             ; 62  - kill
    dq sys_uname_wrapper            ; 63  - uname
    dq 0                            ; 64  - semget
    dq 0                            ; 65  - semop
    dq 0                            ; 66  - semctl
    dq 0                            ; 67  - shmdt
    dq 0                            ; 68  - msgget
    dq 0                            ; 69  - msgsnd
    dq 0                            ; 70  - msgrcv
    dq 0                            ; 71  - msgctl
    dq sys_fcntl_wrapper            ; 72  - fcntl
    dq 0                            ; 73  - flock
    dq 0                            ; 74  - fsync
    dq 0                            ; 75  - fdatasync
    dq 0                            ; 76  - truncate
    dq 0                            ; 77  - ftruncate
    dq 0                            ; 78  - getdents
    dq sys_getcwd_wrapper           ; 79  - getcwd
    dq sys_chdir_wrapper            ; 80  - chdir
    dq 0                            ; 81  - fchdir
    dq 0                            ; 82  - rename
    dq 0                            ; 83  - mkdir
    dq 0                            ; 84  - rmdir
    dq 0                            ; 85  - creat
    dq 0                            ; 86  - link
    dq 0                            ; 87  - unlink
    dq 0                            ; 88  - symlink
    dq 0                            ; 89  - readlink
    dq 0                            ; 90  - chmod
    dq 0                            ; 91  - fchmod
    dq 0                            ; 92  - chown
    dq 0                            ; 93  - fchown
    dq 0                            ; 94  - lchown
    dq sys_umask_wrapper            ; 95  - umask
    dq sys_clock_gettime_wrapper    ; 96  - gettimeofday (close enough)
    dq 0                            ; 97  - getrlimit
    dq sys_getrusage_wrapper        ; 98  - getrusage
    dq 0                            ; 99  - sysinfo
    dq sys_times_wrapper            ; 100 - times
    dq 0                            ; 101 - ptrace
    dq sys_getuid_wrapper           ; 102 - getuid
    dq 0                            ; 103 - syslog
    dq sys_getgid_wrapper           ; 104 - getgid
    dq sys_setuid_wrapper           ; 105 - setuid
    dq sys_setgid_wrapper           ; 106 - setgid
    dq sys_geteuid_wrapper          ; 107 - geteuid
    dq sys_getegid_wrapper          ; 108 - getegid
    dq sys_setpgid_wrapper          ; 109 - setpgid
    dq sys_getppid_wrapper          ; 110 - getppid
    dq 0                            ; 111 - getpgrp
    dq sys_setsid_wrapper           ; 112 - setsid

    ; Fill rest with zeros (not implemented)
    times (POSIX_SYSCALL_MAX - 113) dq 0
