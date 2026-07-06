# MicroKernel POSIX Compatibility Layer

This document describes the POSIX compatibility layer that enables MicroKernel to run Unix-like programs.

## Overview

The POSIX layer provides:
- **File Descriptor Abstraction** - Unix-style file operations
- **Process Management** - fork(), exec(), wait(), exit()
- **Signal Handling** - POSIX signals with sigaction()
- **Linux x86_64 Syscall ABI** - Direct compatibility with Linux binaries

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    User Program (ELF)                        │
│                                                              │
│  printf() → write(1, buf, len) → syscall                    │
└─────────────────────────┬───────────────────────────────────┘
                          │ SYSCALL instruction
                          │ RAX = syscall number
                          │ RDI, RSI, RDX, R10, R8, R9 = args
                          ▼
┌─────────────────────────────────────────────────────────────┐
│              POSIX Syscall Dispatcher                        │
│                (posix_syscall.asm)                           │
│                                                              │
│  Lookup syscall in table → Call appropriate handler          │
└─────────────────────────┬───────────────────────────────────┘
                          │
          ┌───────────────┼───────────────┐
          ▼               ▼               ▼
    ┌──────────┐   ┌──────────┐   ┌──────────┐
    │   VFS    │   │ Process  │   │  Signal  │
    │ (vfs.asm)│   │(process) │   │(signal)  │
    └──────────┘   └──────────┘   └──────────┘
          │               │               │
          └───────────────┼───────────────┘
                          ▼
    ┌─────────────────────────────────────────────────────────┐
    │                 Kernel Core Services                     │
    │        (memory, scheduler, IPC, drivers)                 │
    └─────────────────────────────────────────────────────────┘
```

## Supported System Calls

### File Operations
| Syscall | Number | Status | Description |
|---------|--------|--------|-------------|
| read    | 0      | ✓      | Read from file descriptor |
| write   | 1      | ✓      | Write to file descriptor |
| open    | 2      | ✓      | Open file |
| close   | 3      | ✓      | Close file descriptor |
| stat    | 4      | ✓      | Get file status |
| fstat   | 5      | ✓      | Get file status by fd |
| lseek   | 8      | ✓      | Reposition file offset |
| dup     | 32     | ✓      | Duplicate file descriptor |
| dup2    | 33     | ✓      | Duplicate fd to specific number |
| pipe    | 22     | ✓      | Create pipe |
| fcntl   | 72     | ✓      | File control |
| ioctl   | 16     | ✓      | Device control |

### Memory Management
| Syscall | Number | Status | Description |
|---------|--------|--------|-------------|
| mmap    | 9      | ✓      | Map memory |
| munmap  | 11     | ✓      | Unmap memory |
| brk     | 12     | ✓      | Change data segment size |

### Process Management
| Syscall | Number | Status | Description |
|---------|--------|--------|-------------|
| fork    | 57     | ✓      | Create child process |
| vfork   | 58     | ✓      | Create child (alias to fork) |
| execve  | 59     | ○      | Execute program (stub) |
| exit    | 60     | ✓      | Terminate process |
| wait4   | 61     | ✓      | Wait for child |
| getpid  | 39     | ✓      | Get process ID |
| getppid | 110    | ✓      | Get parent process ID |

### User/Group IDs
| Syscall | Number | Status | Description |
|---------|--------|--------|-------------|
| getuid  | 102    | ✓      | Get user ID |
| getgid  | 104    | ✓      | Get group ID |
| setuid  | 105    | ✓      | Set user ID |
| setgid  | 106    | ✓      | Set group ID |
| geteuid | 107    | ✓      | Get effective user ID |
| getegid | 108    | ✓      | Get effective group ID |

### Process Groups/Sessions
| Syscall | Number | Status | Description |
|---------|--------|--------|-------------|
| setpgid | 109    | ✓      | Set process group ID |
| setsid  | 112    | ✓      | Create session |

### Signals
| Syscall    | Number | Status | Description |
|------------|--------|--------|-------------|
| kill       | 62     | ✓      | Send signal |
| sigaction  | 13     | ✓      | Set signal handler |
| sigprocmask| 14     | ✓      | Block/unblock signals |

### Time
| Syscall       | Number | Status | Description |
|---------------|--------|--------|-------------|
| nanosleep     | 35     | ✓      | Sleep |
| clock_gettime | 228    | ✓      | Get time |
| times         | 100    | ✓      | Get process times |
| getrusage     | 98     | ✓      | Get resource usage |

### Other
| Syscall      | Number | Status | Description |
|--------------|--------|--------|-------------|
| uname        | 63     | ✓      | Get system information |
| getcwd       | 79     | ✓      | Get current directory |
| chdir        | 80     | ✓      | Change directory |
| access       | 21     | ✓      | Check file access |
| umask        | 95     | ✓      | Set file creation mask |
| sched_yield  | 24     | ✓      | Yield processor |

Legend: ✓ = Implemented, ○ = Stub/Partial, (blank) = Not implemented

## Virtual File System

### Device Files

| Path          | Type | Description |
|---------------|------|-------------|
| /dev/console  | char | Console I/O (serial) |
| /dev/tty      | char | Terminal (alias to console) |
| /dev/null     | char | Null device |
| /dev/zero     | char | Zero device |

### File Descriptors

Each process starts with:
- fd 0: stdin (read from console)
- fd 1: stdout (write to console)
- fd 2: stderr (write to console)

Maximum file descriptors per process: 256

### Pipes

Pipes are created with `pipe()` and support:
- Up to 4KB buffer (PIPE_BUF)
- Blocking reads when empty
- EPIPE error when writing to pipe with no readers

## Signal Handling

### Supported Signals

| Signal   | Number | Default Action | Description |
|----------|--------|----------------|-------------|
| SIGHUP   | 1      | Terminate      | Hangup |
| SIGINT   | 2      | Terminate      | Interrupt |
| SIGQUIT  | 3      | Terminate      | Quit |
| SIGILL   | 4      | Terminate      | Illegal instruction |
| SIGTRAP  | 5      | Terminate      | Trace trap |
| SIGABRT  | 6      | Terminate      | Abort |
| SIGBUS   | 7      | Terminate      | Bus error |
| SIGFPE   | 8      | Terminate      | Floating point exception |
| SIGKILL  | 9      | Terminate      | Kill (uncatchable) |
| SIGUSR1  | 10     | Terminate      | User defined 1 |
| SIGSEGV  | 11     | Terminate      | Segmentation fault |
| SIGUSR2  | 12     | Terminate      | User defined 2 |
| SIGPIPE  | 13     | Terminate      | Broken pipe |
| SIGALRM  | 14     | Terminate      | Alarm |
| SIGTERM  | 15     | Terminate      | Termination |
| SIGCHLD  | 17     | Ignore         | Child status changed |
| SIGCONT  | 18     | Continue       | Continue |
| SIGSTOP  | 19     | Stop           | Stop (uncatchable) |
| SIGTSTP  | 20     | Stop           | Keyboard stop |

### Signal Masks

Signals can be blocked using `sigprocmask()`:
- `SIG_BLOCK` - Add signals to blocked set
- `SIG_UNBLOCK` - Remove signals from blocked set
- `SIG_SETMASK` - Set blocked set

Note: SIGKILL and SIGSTOP cannot be blocked.

## Process Model

### Process Creation (fork)

```
Parent Process                    Child Process
┌─────────────┐                  ┌─────────────┐
│   fork()    │─────creates─────▶│   fork()    │
│  returns N  │                  │  returns 0  │
└─────────────┘                  └─────────────┘
      │                                │
      ▼                                ▼
  (continues)                    (new process)
```

fork() duplicates:
- Address space (copy-on-write would be ideal)
- File descriptor table (with shared vnode references)
- Signal handlers
- Process credentials (UID, GID)

fork() does NOT share:
- PID (child gets new PID)
- Parent PID (child's PPID = parent's PID)
- Pending signals (cleared in child)

### Process Termination (exit)

1. Close all file descriptors
2. Send SIGCHLD to parent
3. Reparent children to init (PID 1)
4. Enter zombie state
5. Wait for parent to collect exit status

### Waiting for Children (wait4)

```c
pid_t wait4(pid_t pid, int *status, int options, struct rusage *rusage);
```

- `pid = -1`: Wait for any child
- `pid > 0`: Wait for specific child
- `pid = 0`: Wait for any child in same process group
- `pid < -1`: Wait for any child in process group |pid|

Options:
- `WNOHANG`: Return immediately if no child exited

## Usage Example

```c
#include <unistd.h>
#include <sys/wait.h>
#include <signal.h>

int main() {
    pid_t pid = fork();
    
    if (pid == 0) {
        // Child process
        write(1, "Hello from child\n", 17);
        _exit(42);
    } else {
        // Parent process
        int status;
        wait(&status);
        
        if (WIFEXITED(status)) {
            int exit_code = WEXITSTATUS(status);
            // exit_code == 42
        }
    }
    
    return 0;
}
```

## Error Codes

The POSIX layer uses standard errno values:

| Error   | Value | Description |
|---------|-------|-------------|
| EPERM   | 1     | Operation not permitted |
| ENOENT  | 2     | No such file or directory |
| ESRCH   | 3     | No such process |
| EINTR   | 4     | Interrupted system call |
| EIO     | 5     | I/O error |
| EBADF   | 9     | Bad file descriptor |
| ECHILD  | 10    | No child processes |
| EAGAIN  | 11    | Try again |
| ENOMEM  | 12    | Out of memory |
| EACCES  | 13    | Permission denied |
| EFAULT  | 14    | Bad address |
| EINVAL  | 22    | Invalid argument |
| EMFILE  | 24    | Too many open files |
| ENOSYS  | 38    | Function not implemented |

## Extending the POSIX Layer

### Adding a New System Call

1. Add syscall number to `include/posix.inc`:
```asm
%define POSIX_SYS_MYSYSCALL    NNN
```

2. Implement the handler in appropriate module:
```asm
sys_mysyscall:
    ; RDI, RSI, RDX, R10, R8, R9 = arguments
    ; Return result in RAX
    ret
```

3. Add to syscall table in `posix_syscall.asm`:
```asm
posix_syscall_table:
    ; ...
    dq sys_mysyscall            ; NNN - mysyscall
```

### Adding a New Device

1. Create vnode in `vfs.asm`:
```asm
create_mydevice:
    mov rdi, VNODE_STRUCT_SIZE
    call kmalloc
    ; Initialize vnode fields
    lea rax, [mydevice_fops]
    mov [rbx + VNODE_OPS], rax
    ret
```

2. Implement file operations:
```asm
mydevice_fops:
    dq mydevice_read
    dq mydevice_write
    dq mydevice_lseek
    dq mydevice_ioctl
    dq mydevice_close
    dq mydevice_stat
```

3. Add to pathname lookup in `vfs_lookup`.

## Limitations

Current limitations that differ from full POSIX compliance:

1. **No real filesystem** - Only virtual devices (/dev/*)
2. **No exec** - Cannot load ELF binaries yet
3. **No networking** - Socket syscalls not implemented
4. **No threading** - clone() not implemented
5. **No shared memory** - shmget/shmat not implemented
6. **No semaphores** - semget/semop not implemented
7. **Limited signal delivery** - User-space signal frames not fully implemented

## Future Improvements

- [ ] ELF loader for execve()
- [ ] Copy-on-write for fork()
- [ ] Full signal frame for user handlers
- [ ] In-memory filesystem (tmpfs/ramfs)
- [ ] Socket implementation
- [ ] POSIX threads (pthreads)
- [ ] Shared memory
- [ ] System V IPC
