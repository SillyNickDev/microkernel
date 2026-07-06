; ==============================================================================
; MicroKernel - POSIX Virtual File System Layer
; kernel/posix/vfs.asm
;
; Provides Unix-like file descriptor abstraction and VFS interface
; ==============================================================================

[BITS 64]

%include "include/macros.inc"
%include "include/posix.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global vfs_init
global vfs_open
global vfs_close
global vfs_read
global vfs_write
global vfs_lseek
global vfs_stat
global vfs_fstat
global vfs_dup
global vfs_dup2
global vfs_pipe
global vfs_ioctl
global vfs_fcntl
global fd_alloc
global fd_free
global fd_get
global get_process_fd_table

; ==============================================================================
; External References
; ==============================================================================
extern kmalloc
extern kfree
extern get_current_task

; ==============================================================================
; File Descriptor Entry Structure
; ==============================================================================
; struct fd_entry {
;     uint64_t  flags;        ; 0: Open flags and state
;     uint64_t  position;     ; 8: Current file position
;     void*     vnode;        ; 16: Pointer to vnode
;     void*     ops;          ; 24: File operations table
;     uint32_t  refcount;     ; 32: Reference count
;     uint32_t  fd_flags;     ; 36: FD flags (FD_CLOEXEC)
; }
FD_FLAGS            equ 0
FD_POSITION         equ 8
FD_VNODE            equ 16
FD_OPS              equ 24
FD_REFCOUNT         equ 32
FD_FDFLAGS          equ 36
FD_ENTRY_SIZE       equ 40

; ==============================================================================
; File Operations Table Offsets
; ==============================================================================
FOPS_READ           equ 0
FOPS_WRITE          equ 8
FOPS_LSEEK          equ 16
FOPS_IOCTL          equ 24
FOPS_CLOSE          equ 32
FOPS_STAT           equ 40
FOPS_SIZE           equ 48

; ==============================================================================
; VNode Structure
; ==============================================================================
VNODE_TYPE          equ 0           ; File type
VNODE_MODE          equ 4           ; Permissions
VNODE_UID           equ 8           ; Owner UID
VNODE_GID           equ 12          ; Owner GID
VNODE_SIZE          equ 16          ; File size
VNODE_INODE         equ 24          ; Inode number
VNODE_DEV           equ 32          ; Device ID
VNODE_NLINK         equ 40          ; Link count
VNODE_ATIME         equ 48          ; Access time
VNODE_MTIME         equ 64          ; Modify time
VNODE_CTIME         equ 80          ; Change time
VNODE_DATA          equ 96          ; FS-specific data pointer
VNODE_OPS           equ 104         ; VNode operations
VNODE_REFCOUNT      equ 112         ; Reference count
VNODE_STRUCT_SIZE   equ 120

; ==============================================================================
; VFS Initialization
; ==============================================================================
section .text

vfs_init:
    push rax
    push rcx
    push rdi

    ; Initialize console devices (stdin/stdout/stderr)
    call init_console_devices

    ; Initialize devfs
    call init_devfs

    ; Initialize pipefs
    call init_pipefs

    pop rdi
    pop rcx
    pop rax
    ret

; ==============================================================================
; Initialize Console Devices
; ==============================================================================
init_console_devices:
    push rbx
    push rcx

    ; Create console vnode
    mov rdi, VNODE_STRUCT_SIZE
    call kmalloc
    test rax, rax
    jz .done
    mov [console_vnode], rax

    ; Initialize console vnode
    mov rbx, rax
    mov dword [rbx + VNODE_TYPE], S_IFCHR
    mov dword [rbx + VNODE_MODE], S_IRUSR | S_IWUSR | S_IRGRP | S_IWGRP | S_IROTH | S_IWOTH
    mov qword [rbx + VNODE_SIZE], 0
    mov qword [rbx + VNODE_REFCOUNT], 3     ; stdin, stdout, stderr

    ; Set up console operations
    lea rax, [console_fops]
    mov [rbx + VNODE_OPS], rax

.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Initialize Device Filesystem
; ==============================================================================
init_devfs:
    ; Placeholder for /dev filesystem initialization
    ret

; ==============================================================================
; Initialize Pipe Filesystem
; ==============================================================================
init_pipefs:
    ; Initialize pipe buffer pool
    mov qword [pipe_count], 0
    ret

; ==============================================================================
; Allocate File Descriptor for Current Process
; Returns: RAX = fd number, or -1 on error
; ==============================================================================
fd_alloc:
    push rbx
    push rcx
    push rdx
    push rdi

    ; Get current process FD table
    call get_process_fd_table
    test rax, rax
    jz .no_table
    mov rbx, rax

    ; Find first free FD
    xor rcx, rcx
.find_loop:
    cmp rcx, MAX_FD_PER_PROCESS
    jge .no_free

    mov rax, [rbx + rcx * 8]
    test rax, rax
    jz .found

    inc rcx
    jmp .find_loop

.found:
    ; Allocate FD entry
    push rcx
    mov rdi, FD_ENTRY_SIZE
    call kmalloc
    pop rcx
    test rax, rax
    jz .alloc_fail

    ; Initialize FD entry
    mov qword [rax + FD_FLAGS], 0
    mov qword [rax + FD_POSITION], 0
    mov qword [rax + FD_VNODE], 0
    mov qword [rax + FD_OPS], 0
    mov dword [rax + FD_REFCOUNT], 1
    mov dword [rax + FD_FDFLAGS], 0

    ; Store in table
    mov [rbx + rcx * 8], rax

    ; Return FD number
    mov rax, rcx
    jmp .done

.no_table:
.no_free:
.alloc_fail:
    mov rax, -EMFILE

.done:
    pop rdi
    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Free File Descriptor
; RDI = fd number
; ==============================================================================
fd_free:
    push rax
    push rbx
    push rcx

    ; Validate FD
    cmp rdi, MAX_FD_PER_PROCESS
    jge .done

    ; Get FD table
    push rdi
    call get_process_fd_table
    pop rdi
    test rax, rax
    jz .done
    mov rbx, rax

    ; Get FD entry
    mov rax, [rbx + rdi * 8]
    test rax, rax
    jz .done

    ; Decrement refcount
    dec dword [rax + FD_REFCOUNT]
    jnz .done                       ; Still referenced

    ; Free FD entry
    mov rcx, rax
    mov qword [rbx + rdi * 8], 0    ; Clear table entry

    mov rdi, rcx
    call kfree

.done:
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Get File Descriptor Entry
; RDI = fd number
; Returns: RAX = FD entry pointer, or 0 if invalid
; ==============================================================================
fd_get:
    push rbx

    ; Validate FD
    cmp rdi, MAX_FD_PER_PROCESS
    jge .invalid

    cmp rdi, 0
    jl .invalid

    ; Get FD table
    push rdi
    call get_process_fd_table
    pop rdi
    test rax, rax
    jz .invalid
    mov rbx, rax

    ; Get entry
    mov rax, [rbx + rdi * 8]
    jmp .done

.invalid:
    xor rax, rax

.done:
    pop rbx
    ret

; ==============================================================================
; Get Process FD Table (creates if needed)
; Returns: RAX = pointer to FD table
; ==============================================================================
get_process_fd_table:
    push rbx
    push rcx
    push rdi

    ; Get current task
    call get_current_task
    test rax, rax
    jz .no_task

    ; Check if task has FD table (stored at offset 80 in task struct)
    mov rbx, rax
    mov rax, [rbx + 80]             ; fd_table pointer
    test rax, rax
    jnz .done

    ; Allocate new FD table
    mov rdi, MAX_FD_PER_PROCESS * 8
    call kmalloc
    test rax, rax
    jz .alloc_fail

    ; Clear table
    mov rdi, rax
    push rax
    mov rcx, MAX_FD_PER_PROCESS
    xor rax, rax
    rep stosq
    pop rax

    ; Store in task
    mov [rbx + 80], rax

    ; Set up stdin/stdout/stderr
    push rax
    call setup_std_fds
    pop rax

    jmp .done

.no_task:
    ; Return global kernel FD table
    lea rax, [kernel_fd_table]
    jmp .done

.alloc_fail:
    xor rax, rax

.done:
    pop rdi
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Setup Standard File Descriptors (0, 1, 2)
; ==============================================================================
setup_std_fds:
    push rbx
    push rcx
    push r12

    ; Get FD table
    call get_process_fd_table
    test rax, rax
    jz .done
    mov r12, rax

    ; Setup stdin (fd 0)
    mov rdi, FD_ENTRY_SIZE
    call kmalloc
    test rax, rax
    jz .done
    mov rbx, rax
    
    mov qword [rbx + FD_FLAGS], O_RDONLY
    mov qword [rbx + FD_POSITION], 0
    mov rax, [console_vnode]
    mov [rbx + FD_VNODE], rax
    lea rax, [console_fops]
    mov [rbx + FD_OPS], rax
    mov dword [rbx + FD_REFCOUNT], 1
    mov [r12 + 0], rbx

    ; Setup stdout (fd 1)
    mov rdi, FD_ENTRY_SIZE
    call kmalloc
    test rax, rax
    jz .done
    mov rbx, rax
    
    mov qword [rbx + FD_FLAGS], O_WRONLY
    mov qword [rbx + FD_POSITION], 0
    mov rax, [console_vnode]
    mov [rbx + FD_VNODE], rax
    lea rax, [console_fops]
    mov [rbx + FD_OPS], rax
    mov dword [rbx + FD_REFCOUNT], 1
    mov [r12 + 8], rbx

    ; Setup stderr (fd 2)
    mov rdi, FD_ENTRY_SIZE
    call kmalloc
    test rax, rax
    jz .done
    mov rbx, rax
    
    mov qword [rbx + FD_FLAGS], O_WRONLY
    mov qword [rbx + FD_POSITION], 0
    mov rax, [console_vnode]
    mov [rbx + FD_VNODE], rax
    lea rax, [console_fops]
    mov [rbx + FD_OPS], rax
    mov dword [rbx + FD_REFCOUNT], 1
    mov [r12 + 16], rbx

.done:
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Open
; RDI = pathname
; RSI = flags
; RDX = mode
; Returns: RAX = fd or negative error
; ==============================================================================
vfs_open:
    push rbx
    push rcx
    push r12
    push r13
    push r14

    mov r12, rdi                    ; pathname
    mov r13, rsi                    ; flags
    mov r14, rdx                    ; mode

    ; Allocate FD
    call fd_alloc
    cmp rax, 0
    jl .error
    mov rbx, rax                    ; Save FD number

    ; Get FD entry
    mov rdi, rbx
    call fd_get
    test rax, rax
    jz .close_fd
    mov rcx, rax                    ; FD entry

    ; Resolve pathname to vnode
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    call vfs_lookup
    test rax, rax
    jz .close_fd

    ; Set up FD entry
    mov [rcx + FD_VNODE], rax
    mov [rcx + FD_FLAGS], r13
    mov qword [rcx + FD_POSITION], 0

    ; Get file operations from vnode
    mov rax, [rcx + FD_VNODE]
    mov rax, [rax + VNODE_OPS]
    mov [rcx + FD_OPS], rax

    ; Handle O_APPEND
    test r13, O_APPEND
    jz .no_append
    mov rax, [rcx + FD_VNODE]
    mov rax, [rax + VNODE_SIZE]
    mov [rcx + FD_POSITION], rax
.no_append:

    ; Handle O_TRUNC
    test r13, O_TRUNC
    jz .no_trunc
    ; TODO: Truncate file
.no_trunc:

    mov rax, rbx                    ; Return FD
    jmp .done

.close_fd:
    mov rdi, rbx
    call fd_free
    mov rax, -ENOENT
    jmp .done

.error:
    ; RAX already contains error

.done:
    pop r14
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Lookup - Resolve pathname to vnode
; RDI = pathname
; RSI = flags
; RDX = mode
; Returns: RAX = vnode pointer or 0
; ==============================================================================
vfs_lookup:
    push rbx
    push rcx

    ; Check for special paths
    mov rbx, rdi

    ; /dev/console, /dev/tty
    lea rcx, [dev_console_path]
    call str_compare
    test rax, rax
    jz .is_console

    lea rcx, [dev_tty_path]
    mov rdi, rbx
    call str_compare
    test rax, rax
    jz .is_console

    ; /dev/null
    lea rcx, [dev_null_path]
    mov rdi, rbx
    call str_compare
    test rax, rax
    jz .is_null

    ; /dev/zero
    lea rcx, [dev_zero_path]
    mov rdi, rbx
    call str_compare
    test rax, rax
    jz .is_zero

    ; Path not found
    xor rax, rax
    jmp .done

.is_console:
    mov rax, [console_vnode]
    jmp .done

.is_null:
    mov rax, [null_vnode]
    test rax, rax
    jnz .done
    call create_null_device
    jmp .done

.is_zero:
    mov rax, [zero_vnode]
    test rax, rax
    jnz .done
    call create_zero_device
    jmp .done

.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Close
; RDI = fd
; Returns: RAX = 0 or negative error
; ==============================================================================
vfs_close:
    push rbx
    push rcx

    ; Get FD entry
    call fd_get
    test rax, rax
    jz .bad_fd
    mov rbx, rax

    ; Call close operation if defined
    mov rax, [rbx + FD_OPS]
    test rax, rax
    jz .no_close_op

    mov rax, [rax + FOPS_CLOSE]
    test rax, rax
    jz .no_close_op

    push rdi
    mov rdi, rbx
    call rax
    pop rdi

.no_close_op:
    ; Free FD
    call fd_free

    xor rax, rax
    jmp .done

.bad_fd:
    mov rax, -EBADF

.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Read
; RDI = fd
; RSI = buffer
; RDX = count
; Returns: RAX = bytes read or negative error
; ==============================================================================
vfs_read:
    push rbx
    push rcx
    push r12
    push r13

    mov r12, rsi                    ; buffer
    mov r13, rdx                    ; count

    ; Get FD entry
    call fd_get
    test rax, rax
    jz .bad_fd
    mov rbx, rax

    ; Check read permission
    mov rax, [rbx + FD_FLAGS]
    and rax, O_ACCMODE
    cmp rax, O_WRONLY
    je .bad_fd

    ; Get read operation
    mov rax, [rbx + FD_OPS]
    test rax, rax
    jz .no_op
    mov rcx, [rax + FOPS_READ]
    test rcx, rcx
    jz .no_op

    ; Call read(fd_entry, buffer, count)
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call rcx

    ; Update position
    test rax, rax
    jle .done
    add [rbx + FD_POSITION], rax
    jmp .done

.bad_fd:
    mov rax, -EBADF
    jmp .done

.no_op:
    mov rax, -EINVAL

.done:
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Write
; RDI = fd
; RSI = buffer
; RDX = count
; Returns: RAX = bytes written or negative error
; ==============================================================================
vfs_write:
    push rbx
    push rcx
    push r12
    push r13

    mov r12, rsi                    ; buffer
    mov r13, rdx                    ; count

    ; Get FD entry
    call fd_get
    test rax, rax
    jz .bad_fd
    mov rbx, rax

    ; Check write permission
    mov rax, [rbx + FD_FLAGS]
    and rax, O_ACCMODE
    cmp rax, O_RDONLY
    je .bad_fd

    ; Get write operation
    mov rax, [rbx + FD_OPS]
    test rax, rax
    jz .no_op
    mov rcx, [rax + FOPS_WRITE]
    test rcx, rcx
    jz .no_op

    ; Call write(fd_entry, buffer, count)
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call rcx

    ; Update position
    test rax, rax
    jle .done
    add [rbx + FD_POSITION], rax
    jmp .done

.bad_fd:
    mov rax, -EBADF
    jmp .done

.no_op:
    mov rax, -EINVAL

.done:
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Lseek
; RDI = fd
; RSI = offset
; RDX = whence
; Returns: RAX = new position or negative error
; ==============================================================================
vfs_lseek:
    push rbx
    push rcx

    ; Get FD entry
    call fd_get
    test rax, rax
    jz .bad_fd
    mov rbx, rax

    ; Calculate new position based on whence
    cmp rdx, SEEK_SET
    je .seek_set
    cmp rdx, SEEK_CUR
    je .seek_cur
    cmp rdx, SEEK_END
    je .seek_end
    jmp .invalid

.seek_set:
    mov rax, rsi
    jmp .set_pos

.seek_cur:
    mov rax, [rbx + FD_POSITION]
    add rax, rsi
    jmp .set_pos

.seek_end:
    mov rcx, [rbx + FD_VNODE]
    mov rax, [rcx + VNODE_SIZE]
    add rax, rsi
    jmp .set_pos

.set_pos:
    ; Check for negative position
    test rax, rax
    js .invalid

    mov [rbx + FD_POSITION], rax
    jmp .done

.bad_fd:
    mov rax, -EBADF
    jmp .done

.invalid:
    mov rax, -EINVAL

.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Stat
; RDI = pathname
; RSI = stat buffer
; Returns: RAX = 0 or negative error
; ==============================================================================
vfs_stat:
    push rbx
    push rcx
    push r12

    mov r12, rsi                    ; stat buffer

    ; Lookup vnode
    xor rsi, rsi
    xor rdx, rdx
    call vfs_lookup
    test rax, rax
    jz .not_found
    mov rbx, rax

    ; Fill stat buffer
    call fill_stat_buffer

    xor rax, rax
    jmp .done

.not_found:
    mov rax, -ENOENT

.done:
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Fstat
; RDI = fd
; RSI = stat buffer
; Returns: RAX = 0 or negative error
; ==============================================================================
vfs_fstat:
    push rbx
    push r12

    mov r12, rsi                    ; stat buffer

    ; Get FD entry
    call fd_get
    test rax, rax
    jz .bad_fd

    ; Get vnode
    mov rbx, [rax + FD_VNODE]
    test rbx, rbx
    jz .bad_fd

    ; Fill stat buffer
    call fill_stat_buffer

    xor rax, rax
    jmp .done

.bad_fd:
    mov rax, -EBADF

.done:
    pop r12
    pop rbx
    ret

; ==============================================================================
; Fill Stat Buffer from VNode
; RBX = vnode
; R12 = stat buffer
; ==============================================================================
fill_stat_buffer:
    push rax
    push rcx

    ; st_dev
    mov rax, [rbx + VNODE_DEV]
    mov [r12 + STAT_DEV], rax

    ; st_ino
    mov rax, [rbx + VNODE_INODE]
    mov [r12 + STAT_INO], rax

    ; st_nlink
    mov rax, [rbx + VNODE_NLINK]
    mov [r12 + STAT_NLINK], rax

    ; st_mode
    mov eax, [rbx + VNODE_MODE]
    or eax, [rbx + VNODE_TYPE]
    mov [r12 + STAT_MODE], eax

    ; st_uid
    mov eax, [rbx + VNODE_UID]
    mov [r12 + STAT_UID], eax

    ; st_gid
    mov eax, [rbx + VNODE_GID]
    mov [r12 + STAT_GID], eax

    ; st_rdev
    mov rax, [rbx + VNODE_DEV]
    mov [r12 + STAT_RDEV], rax

    ; st_size
    mov rax, [rbx + VNODE_SIZE]
    mov [r12 + STAT_SIZE], rax

    ; st_blksize
    mov qword [r12 + STAT_BLKSIZE], 4096

    ; st_blocks
    mov rax, [rbx + VNODE_SIZE]
    add rax, 511
    shr rax, 9                      ; / 512
    mov [r12 + STAT_BLOCKS], rax

    ; Times (copy from vnode)
    mov rcx, 16
    lea rax, [rbx + VNODE_ATIME]
    lea rdx, [r12 + STAT_ATIME]
    push rdi
    push rsi
    mov rdi, rdx
    mov rsi, rax
    rep movsb
    pop rsi
    pop rdi

    ; mtime
    mov rcx, 16
    lea rax, [rbx + VNODE_MTIME]
    lea rdx, [r12 + STAT_MTIME]
    push rdi
    push rsi
    mov rdi, rdx
    mov rsi, rax
    rep movsb
    pop rsi
    pop rdi

    ; ctime
    mov rcx, 16
    lea rax, [rbx + VNODE_CTIME]
    lea rdx, [r12 + STAT_CTIME]
    push rdi
    push rsi
    mov rdi, rdx
    mov rsi, rax
    rep movsb
    pop rsi
    pop rdi

    pop rcx
    pop rax
    ret

; ==============================================================================
; VFS Dup
; RDI = old fd
; Returns: RAX = new fd or negative error
; ==============================================================================
vfs_dup:
    push rbx
    push rcx

    ; Get old FD entry
    call fd_get
    test rax, rax
    jz .bad_fd
    mov rbx, rax

    ; Allocate new FD
    push rbx
    call fd_alloc
    pop rbx
    cmp rax, 0
    jl .done
    mov rcx, rax                    ; New FD number

    ; Get new FD entry
    push rcx
    mov rdi, rcx
    call fd_get
    pop rcx
    test rax, rax
    jz .bad_fd

    ; Copy old entry to new
    push rdi
    push rsi
    mov rdi, rax
    mov rsi, rbx
    push rcx
    mov rcx, FD_ENTRY_SIZE
    rep movsb
    pop rcx
    pop rsi
    pop rdi

    ; Increment vnode refcount
    mov rax, [rbx + FD_VNODE]
    test rax, rax
    jz .no_vnode
    inc qword [rax + VNODE_REFCOUNT]
.no_vnode:

    mov rax, rcx                    ; Return new FD
    jmp .done

.bad_fd:
    mov rax, -EBADF

.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Dup2
; RDI = old fd
; RSI = new fd
; Returns: RAX = new fd or negative error
; ==============================================================================
vfs_dup2:
    push rbx
    push rcx
    push r12

    mov r12, rsi                    ; Save target FD

    ; Same FD? Just return
    cmp rdi, rsi
    je .same_fd

    ; Validate new FD range
    cmp rsi, MAX_FD_PER_PROCESS
    jge .bad_fd
    cmp rsi, 0
    jl .bad_fd

    ; Get old FD entry
    call fd_get
    test rax, rax
    jz .bad_fd
    mov rbx, rax

    ; Close new FD if open
    push rbx
    mov rdi, r12
    call fd_get
    test rax, rax
    jz .not_open
    mov rdi, r12
    call vfs_close
.not_open:
    pop rbx

    ; Get FD table
    push rbx
    call get_process_fd_table
    pop rbx
    test rax, rax
    jz .bad_fd
    mov rcx, rax

    ; Allocate new entry
    push rbx
    push rcx
    mov rdi, FD_ENTRY_SIZE
    call kmalloc
    pop rcx
    pop rbx
    test rax, rax
    jz .no_mem

    ; Copy entry
    push rdi
    push rsi
    mov rdi, rax
    mov rsi, rbx
    push rax
    push rcx
    mov rcx, FD_ENTRY_SIZE
    rep movsb
    pop rcx
    pop rax
    pop rsi
    pop rdi

    ; Store in table
    mov [rcx + r12 * 8], rax

    ; Increment vnode refcount
    mov rax, [rbx + FD_VNODE]
    test rax, rax
    jz .no_vnode2
    inc qword [rax + VNODE_REFCOUNT]
.no_vnode2:

.same_fd:
    mov rax, r12
    jmp .done

.bad_fd:
    mov rax, -EBADF
    jmp .done

.no_mem:
    mov rax, -ENOMEM

.done:
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Pipe
; RDI = int pipefd[2]
; Returns: RAX = 0 or negative error
; ==============================================================================
vfs_pipe:
    push rbx
    push rcx
    push r12
    push r13
    push r14

    mov r14, rdi                    ; pipefd array

    ; Allocate pipe structure
    mov rdi, PIPE_STRUCT_SIZE
    call kmalloc
    test rax, rax
    jz .no_mem
    mov r12, rax

    ; Initialize pipe
    mov qword [r12 + PIPE_READ_POS], 0
    mov qword [r12 + PIPE_WRITE_POS], 0
    mov qword [r12 + PIPE_SIZE], 0
    mov dword [r12 + PIPE_READERS], 1
    mov dword [r12 + PIPE_WRITERS], 1

    ; Allocate pipe buffer
    mov rdi, PIPE_BUF
    call kmalloc
    test rax, rax
    jz .no_mem_free_pipe
    mov [r12 + PIPE_BUFFER], rax

    ; Create read-end FD
    call fd_alloc
    cmp rax, 0
    jl .no_mem_free_buf
    mov rbx, rax                    ; Read FD

    ; Set up read FD entry
    mov rdi, rbx
    call fd_get
    mov qword [rax + FD_FLAGS], O_RDONLY
    mov [rax + FD_VNODE], r12
    lea rcx, [pipe_fops]
    mov [rax + FD_OPS], rcx

    ; Create write-end FD
    call fd_alloc
    cmp rax, 0
    jl .close_read_fd
    mov r13, rax                    ; Write FD

    ; Set up write FD entry
    mov rdi, r13
    call fd_get
    mov qword [rax + FD_FLAGS], O_WRONLY
    mov [rax + FD_VNODE], r12
    lea rcx, [pipe_fops]
    mov [rax + FD_OPS], rcx

    ; Store FDs in array
    mov [r14], ebx                  ; pipefd[0] = read
    mov [r14 + 4], r13d             ; pipefd[1] = write

    xor rax, rax
    jmp .done

.close_read_fd:
    mov rdi, rbx
    call fd_free

.no_mem_free_buf:
    mov rdi, [r12 + PIPE_BUFFER]
    call kfree

.no_mem_free_pipe:
    mov rdi, r12
    call kfree

.no_mem:
    mov rax, -ENOMEM

.done:
    pop r14
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Ioctl
; RDI = fd
; RSI = request
; RDX = arg
; Returns: RAX = result or negative error
; ==============================================================================
vfs_ioctl:
    push rbx
    push rcx
    push r12
    push r13

    mov r12, rsi                    ; request
    mov r13, rdx                    ; arg

    ; Get FD entry
    call fd_get
    test rax, rax
    jz .bad_fd
    mov rbx, rax

    ; Get ioctl operation
    mov rax, [rbx + FD_OPS]
    test rax, rax
    jz .not_supported
    mov rcx, [rax + FOPS_IOCTL]
    test rcx, rcx
    jz .not_supported

    ; Call ioctl(fd_entry, request, arg)
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call rcx
    jmp .done

.bad_fd:
    mov rax, -EBADF
    jmp .done

.not_supported:
    mov rax, -ENOTTY

.done:
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; VFS Fcntl
; RDI = fd
; RSI = cmd
; RDX = arg
; Returns: RAX = result or negative error
; ==============================================================================
vfs_fcntl:
    push rbx

    ; Get FD entry
    call fd_get
    test rax, rax
    jz .bad_fd
    mov rbx, rax

    ; Handle command
    cmp rsi, F_DUPFD
    je .dupfd
    cmp rsi, F_GETFD
    je .getfd
    cmp rsi, F_SETFD
    je .setfd
    cmp rsi, F_GETFL
    je .getfl
    cmp rsi, F_SETFL
    je .setfl
    jmp .invalid

.dupfd:
    ; Duplicate FD to >= arg
    push rdx
    call vfs_dup
    pop rdx
    ; TODO: Ensure result >= arg
    jmp .done

.getfd:
    mov eax, [rbx + FD_FDFLAGS]
    jmp .done

.setfd:
    mov [rbx + FD_FDFLAGS], edx
    xor eax, eax
    jmp .done

.getfl:
    mov rax, [rbx + FD_FLAGS]
    jmp .done

.setfl:
    ; Can only change certain flags
    and rdx, O_APPEND | O_NONBLOCK
    mov rax, [rbx + FD_FLAGS]
    and rax, ~(O_APPEND | O_NONBLOCK)
    or rax, rdx
    mov [rbx + FD_FLAGS], rax
    xor rax, rax
    jmp .done

.bad_fd:
    mov rax, -EBADF
    jmp .done

.invalid:
    mov rax, -EINVAL

.done:
    pop rbx
    ret

; ==============================================================================
; String Compare Helper
; RDI = string 1
; RCX = string 2
; Returns: RAX = 0 if equal
; ==============================================================================
str_compare:
    push rsi
    mov rsi, rcx
.loop:
    mov al, [rdi]
    mov cl, [rsi]
    cmp al, cl
    jne .not_equal
    test al, al
    jz .equal
    inc rdi
    inc rsi
    jmp .loop
.equal:
    xor rax, rax
    jmp .done
.not_equal:
    mov rax, 1
.done:
    pop rsi
    ret

; ==============================================================================
; Create /dev/null Device
; ==============================================================================
create_null_device:
    push rbx

    mov rdi, VNODE_STRUCT_SIZE
    call kmalloc
    test rax, rax
    jz .done
    mov rbx, rax
    mov [null_vnode], rax

    mov dword [rbx + VNODE_TYPE], S_IFCHR
    mov dword [rbx + VNODE_MODE], S_IRUSR | S_IWUSR | S_IRGRP | S_IWGRP | S_IROTH | S_IWOTH
    lea rax, [null_fops]
    mov [rbx + VNODE_OPS], rax

    mov rax, rbx
.done:
    pop rbx
    ret

; ==============================================================================
; Create /dev/zero Device
; ==============================================================================
create_zero_device:
    push rbx

    mov rdi, VNODE_STRUCT_SIZE
    call kmalloc
    test rax, rax
    jz .done
    mov rbx, rax
    mov [zero_vnode], rax

    mov dword [rbx + VNODE_TYPE], S_IFCHR
    mov dword [rbx + VNODE_MODE], S_IRUSR | S_IWUSR | S_IRGRP | S_IWGRP | S_IROTH | S_IWOTH
    lea rax, [zero_fops]
    mov [rbx + VNODE_OPS], rax

    mov rax, rbx
.done:
    pop rbx
    ret

; ==============================================================================
; Console Device Operations
; ==============================================================================

; Console read - read from serial
console_read:
    push rbx
    push rcx
    push rdx

    mov rbx, rsi                    ; buffer
    mov rcx, rdx                    ; count
    xor rax, rax                    ; bytes read

.read_loop:
    test rcx, rcx
    jz .done

    ; Check if data available
    mov dx, COM1_LINE_STATUS
    in al, dx
    test al, 0x01
    jz .done                        ; No data available

    ; Read character
    mov dx, COM1_DATA
    in al, dx
    mov [rbx], al

    inc rbx
    inc qword [rsp - 8]             ; Count bytes read
    dec rcx
    jmp .read_loop

.done:
    ; Calculate bytes read
    mov rax, rdx
    sub rax, rcx

    pop rdx
    pop rcx
    pop rbx
    ret

; Console write - write to serial and VGA
console_write:
    push rbx
    push rcx
    push rdx

    mov rbx, rsi                    ; buffer
    mov rcx, rdx                    ; count
    xor rax, rax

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

    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Null Device Operations
; ==============================================================================
null_read:
    xor rax, rax                    ; EOF
    ret

null_write:
    mov rax, rdx                    ; Discard, return count
    ret

; ==============================================================================
; Zero Device Operations
; ==============================================================================
zero_read:
    push rcx
    push rdi

    mov rdi, rsi                    ; buffer
    mov rcx, rdx                    ; count
    xor al, al
    rep stosb

    mov rax, rdx                    ; Return count

    pop rdi
    pop rcx
    ret

zero_write:
    mov rax, rdx                    ; Discard, return count
    ret

; ==============================================================================
; Pipe Structure
; ==============================================================================
PIPE_BUFFER         equ 0           ; Buffer pointer
PIPE_READ_POS       equ 8           ; Read position
PIPE_WRITE_POS      equ 16          ; Write position
PIPE_SIZE           equ 24          ; Current data size
PIPE_READERS        equ 32          ; Reader count
PIPE_WRITERS        equ 36          ; Writer count
PIPE_STRUCT_SIZE    equ 40

; ==============================================================================
; Pipe Operations
; ==============================================================================
pipe_read:
    push rbx
    push rcx
    push r12
    push r13

    mov r12, rsi                    ; buffer
    mov r13, rdx                    ; count

    ; Get pipe from vnode
    mov rbx, [rdi + FD_VNODE]

    ; Check if data available
    mov rax, [rbx + PIPE_SIZE]
    test rax, rax
    jz .check_writers

    ; Read data
    cmp r13, rax
    jle .count_ok
    mov r13, rax                    ; Limit to available
.count_ok:

    mov rsi, [rbx + PIPE_BUFFER]
    add rsi, [rbx + PIPE_READ_POS]
    mov rdi, r12
    mov rcx, r13
    rep movsb

    ; Update read position and size
    add [rbx + PIPE_READ_POS], r13
    sub [rbx + PIPE_SIZE], r13

    ; Wrap read position
    mov rax, [rbx + PIPE_READ_POS]
    cmp rax, PIPE_BUF
    jl .no_wrap
    sub qword [rbx + PIPE_READ_POS], PIPE_BUF
.no_wrap:

    mov rax, r13
    jmp .done

.check_writers:
    ; No writers? EOF
    cmp dword [rbx + PIPE_WRITERS], 0
    je .eof

    ; Would block (return EAGAIN for now)
    mov rax, -EAGAIN
    jmp .done

.eof:
    xor rax, rax

.done:
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

pipe_write:
    push rbx
    push rcx
    push r12
    push r13

    mov r12, rsi                    ; buffer
    mov r13, rdx                    ; count

    ; Get pipe from vnode
    mov rbx, [rdi + FD_VNODE]

    ; Check for readers
    cmp dword [rbx + PIPE_READERS], 0
    je .broken_pipe

    ; Check space available
    mov rax, PIPE_BUF
    sub rax, [rbx + PIPE_SIZE]
    test rax, rax
    jz .would_block

    ; Limit to available space
    cmp r13, rax
    jle .space_ok
    mov r13, rax
.space_ok:

    ; Write data
    mov rdi, [rbx + PIPE_BUFFER]
    add rdi, [rbx + PIPE_WRITE_POS]
    mov rsi, r12
    mov rcx, r13
    rep movsb

    ; Update write position and size
    add [rbx + PIPE_WRITE_POS], r13
    add [rbx + PIPE_SIZE], r13

    ; Wrap write position
    mov rax, [rbx + PIPE_WRITE_POS]
    cmp rax, PIPE_BUF
    jl .no_wrap
    sub qword [rbx + PIPE_WRITE_POS], PIPE_BUF
.no_wrap:

    mov rax, r13
    jmp .done

.broken_pipe:
    mov rax, -EPIPE
    jmp .done

.would_block:
    mov rax, -EAGAIN

.done:
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

; Device paths
dev_console_path:   db "/dev/console", 0
dev_tty_path:       db "/dev/tty", 0
dev_null_path:      db "/dev/null", 0
dev_zero_path:      db "/dev/zero", 0

; Console file operations
console_fops:
    dq console_read                 ; read
    dq console_write                ; write
    dq 0                            ; lseek
    dq 0                            ; ioctl
    dq 0                            ; close
    dq 0                            ; stat

; Null device operations
null_fops:
    dq null_read
    dq null_write
    dq 0
    dq 0
    dq 0
    dq 0

; Zero device operations
zero_fops:
    dq zero_read
    dq zero_write
    dq 0
    dq 0
    dq 0
    dq 0

; Pipe operations
pipe_fops:
    dq pipe_read
    dq pipe_write
    dq 0
    dq 0
    dq 0
    dq 0

; VFS state
console_vnode:      dq 0
null_vnode:         dq 0
zero_vnode:         dq 0
pipe_count:         dq 0

; ==============================================================================
; BSS Section
; ==============================================================================
section .bss

; Kernel FD table (for kernel threads)
align 8
kernel_fd_table:
    resq MAX_FD_PER_PROCESS
