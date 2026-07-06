; ==============================================================================
; MicroKernel - POSIX Compatibility Layer
; include/posix.inc
;
; POSIX constants, structures, and macros for Unix compatibility
; ==============================================================================

%ifndef POSIX_INC
%define POSIX_INC

; ==============================================================================
; POSIX System Call Numbers (Linux x86_64 ABI compatible)
; ==============================================================================
%define POSIX_SYS_READ          0
%define POSIX_SYS_WRITE         1
%define POSIX_SYS_OPEN          2
%define POSIX_SYS_CLOSE         3
%define POSIX_SYS_STAT          4
%define POSIX_SYS_FSTAT         5
%define POSIX_SYS_LSTAT         6
%define POSIX_SYS_POLL          7
%define POSIX_SYS_LSEEK         8
%define POSIX_SYS_MMAP          9
%define POSIX_SYS_MPROTECT      10
%define POSIX_SYS_MUNMAP        11
%define POSIX_SYS_BRK           12
%define POSIX_SYS_IOCTL         16
%define POSIX_SYS_ACCESS        21
%define POSIX_SYS_PIPE          22
%define POSIX_SYS_SELECT        23
%define POSIX_SYS_SCHED_YIELD   24
%define POSIX_SYS_DUP           32
%define POSIX_SYS_DUP2          33
%define POSIX_SYS_PAUSE         34
%define POSIX_SYS_NANOSLEEP     35
%define POSIX_SYS_GETPID        39
%define POSIX_SYS_FORK          57
%define POSIX_SYS_VFORK         58
%define POSIX_SYS_EXECVE        59
%define POSIX_SYS_EXIT          60
%define POSIX_SYS_WAIT4         61
%define POSIX_SYS_KILL          62
%define POSIX_SYS_UNAME         63
%define POSIX_SYS_FCNTL         72
%define POSIX_SYS_FTRUNCATE     77
%define POSIX_SYS_GETDENTS      78
%define POSIX_SYS_GETCWD        79
%define POSIX_SYS_CHDIR         80
%define POSIX_SYS_FCHDIR        81
%define POSIX_SYS_RENAME        82
%define POSIX_SYS_MKDIR         83
%define POSIX_SYS_RMDIR         84
%define POSIX_SYS_CREAT         85
%define POSIX_SYS_LINK          86
%define POSIX_SYS_UNLINK        87
%define POSIX_SYS_SYMLINK       88
%define POSIX_SYS_READLINK      89
%define POSIX_SYS_CHMOD         90
%define POSIX_SYS_CHOWN         92
%define POSIX_SYS_UMASK         95
%define POSIX_SYS_GETUID        102
%define POSIX_SYS_GETGID        104
%define POSIX_SYS_SETUID        105
%define POSIX_SYS_SETGID        106
%define POSIX_SYS_GETEUID       107
%define POSIX_SYS_GETEGID       108
%define POSIX_SYS_SETPGID       109
%define POSIX_SYS_GETPPID       110
%define POSIX_SYS_GETPGRP       111
%define POSIX_SYS_SETSID        112
%define POSIX_SYS_SIGACTION     13
%define POSIX_SYS_SIGPROCMASK   14
%define POSIX_SYS_SIGRETURN     15
%define POSIX_SYS_GETRUSAGE     98
%define POSIX_SYS_TIMES         100
%define POSIX_SYS_GETRLIMIT     97
%define POSIX_SYS_SETRLIMIT     160
%define POSIX_SYS_GETTIMEOFDAY  96
%define POSIX_SYS_SETTIMEOFDAY  164
%define POSIX_SYS_CLOCK_GETTIME 228
%define POSIX_SYS_CLOCK_SETTIME 227

; ==============================================================================
; Error Numbers (errno values)
; ==============================================================================
%define EPERM           1       ; Operation not permitted
%define ENOENT          2       ; No such file or directory
%define ESRCH           3       ; No such process
%define EINTR           4       ; Interrupted system call
%define EIO             5       ; I/O error
%define ENXIO           6       ; No such device or address
%define E2BIG           7       ; Argument list too long
%define ENOEXEC         8       ; Exec format error
%define EBADF           9       ; Bad file number
%define ECHILD          10      ; No child processes
%define EAGAIN          11      ; Try again
%define ENOMEM          12      ; Out of memory
%define EACCES          13      ; Permission denied
%define EFAULT          14      ; Bad address
%define ENOTBLK         15      ; Block device required
%define EBUSY           16      ; Device or resource busy
%define EEXIST          17      ; File exists
%define EXDEV           18      ; Cross-device link
%define ENODEV          19      ; No such device
%define ENOTDIR         20      ; Not a directory
%define EISDIR          21      ; Is a directory
%define EINVAL          22      ; Invalid argument
%define ENFILE          23      ; File table overflow
%define EMFILE          24      ; Too many open files
%define ENOTTY          25      ; Not a typewriter
%define ETXTBSY         26      ; Text file busy
%define EFBIG           27      ; File too large
%define ENOSPC          28      ; No space left on device
%define ESPIPE          29      ; Illegal seek
%define EROFS           30      ; Read-only file system
%define EMLINK          31      ; Too many links
%define EPIPE           32      ; Broken pipe
%define EDOM            33      ; Math argument out of domain
%define ERANGE          34      ; Math result not representable
%define EDEADLK         35      ; Resource deadlock would occur
%define ENAMETOOLONG    36      ; File name too long
%define ENOLCK          37      ; No record locks available
%define ENOSYS          38      ; Function not implemented
%define ENOTEMPTY       39      ; Directory not empty
%define ELOOP           40      ; Too many symbolic links
%define EWOULDBLOCK     EAGAIN  ; Operation would block
%define ENOMSG          42      ; No message of desired type
%define EIDRM           43      ; Identifier removed

; ==============================================================================
; File Open Flags (O_* flags)
; ==============================================================================
%define O_RDONLY        0x0000
%define O_WRONLY        0x0001
%define O_RDWR          0x0002
%define O_ACCMODE       0x0003
%define O_CREAT         0x0040
%define O_EXCL          0x0080
%define O_NOCTTY        0x0100
%define O_TRUNC         0x0200
%define O_APPEND        0x0400
%define O_NONBLOCK      0x0800
%define O_DSYNC         0x1000
%define O_SYNC          0x101000
%define O_RSYNC         0x101000
%define O_DIRECTORY     0x10000
%define O_NOFOLLOW      0x20000
%define O_CLOEXEC       0x80000

; ==============================================================================
; File Mode Bits
; ==============================================================================
%define S_IFMT          0o170000    ; Type mask
%define S_IFSOCK        0o140000    ; Socket
%define S_IFLNK         0o120000    ; Symbolic link
%define S_IFREG         0o100000    ; Regular file
%define S_IFBLK         0o060000    ; Block device
%define S_IFDIR         0o040000    ; Directory
%define S_IFCHR         0o020000    ; Character device
%define S_IFIFO         0o010000    ; FIFO

%define S_ISUID         0o4000      ; Set UID bit
%define S_ISGID         0o2000      ; Set GID bit
%define S_ISVTX         0o1000      ; Sticky bit

%define S_IRWXU         0o0700      ; Owner RWX
%define S_IRUSR         0o0400      ; Owner read
%define S_IWUSR         0o0200      ; Owner write
%define S_IXUSR         0o0100      ; Owner execute

%define S_IRWXG         0o0070      ; Group RWX
%define S_IRGRP         0o0040      ; Group read
%define S_IWGRP         0o0020      ; Group write
%define S_IXGRP         0o0010      ; Group execute

%define S_IRWXO         0o0007      ; Others RWX
%define S_IROTH         0o0004      ; Others read
%define S_IWOTH         0o0002      ; Others write
%define S_IXOTH         0o0001      ; Others execute

; ==============================================================================
; Seek Constants
; ==============================================================================
%define SEEK_SET        0           ; Seek from beginning
%define SEEK_CUR        1           ; Seek from current position
%define SEEK_END        2           ; Seek from end

; ==============================================================================
; Signal Numbers
; ==============================================================================
%define SIGHUP          1           ; Hangup
%define SIGINT          2           ; Interrupt
%define SIGQUIT         3           ; Quit
%define SIGILL          4           ; Illegal instruction
%define SIGTRAP         5           ; Trace trap
%define SIGABRT         6           ; Abort
%define SIGBUS          7           ; Bus error
%define SIGFPE          8           ; Floating point exception
%define SIGKILL         9           ; Kill (cannot be caught)
%define SIGUSR1         10          ; User defined signal 1
%define SIGSEGV         11          ; Segmentation violation
%define SIGUSR2         12          ; User defined signal 2
%define SIGPIPE         13          ; Broken pipe
%define SIGALRM         14          ; Alarm clock
%define SIGTERM         15          ; Termination
%define SIGSTKFLT       16          ; Stack fault
%define SIGCHLD         17          ; Child status changed
%define SIGCONT         18          ; Continue
%define SIGSTOP         19          ; Stop (cannot be caught)
%define SIGTSTP         20          ; Keyboard stop
%define SIGTTIN         21          ; Background read from tty
%define SIGTTOU         22          ; Background write to tty
%define SIGURG          23          ; Urgent condition on socket
%define SIGXCPU         24          ; CPU limit exceeded
%define SIGXFSZ         25          ; File size limit exceeded
%define SIGVTALRM       26          ; Virtual alarm clock
%define SIGPROF         27          ; Profiling alarm clock
%define SIGWINCH        28          ; Window size change
%define SIGIO           29          ; I/O now possible
%define SIGPWR          30          ; Power failure restart
%define SIGSYS          31          ; Bad system call

%define NSIG            32          ; Number of signals

; Signal action flags
%define SA_NOCLDSTOP    0x00000001
%define SA_NOCLDWAIT    0x00000002
%define SA_SIGINFO      0x00000004
%define SA_RESTORER     0x04000000
%define SA_ONSTACK      0x08000000
%define SA_RESTART      0x10000000
%define SA_NODEFER      0x40000000
%define SA_RESETHAND    0x80000000

%define SIG_DFL         0           ; Default signal handling
%define SIG_IGN         1           ; Ignore signal
%define SIG_ERR         -1          ; Error return

; ==============================================================================
; Wait Options
; ==============================================================================
%define WNOHANG         0x00000001
%define WUNTRACED       0x00000002
%define WSTOPPED        WUNTRACED
%define WEXITED         0x00000004
%define WCONTINUED      0x00000008
%define WNOWAIT         0x01000000

; ==============================================================================
; Memory Protection Flags
; ==============================================================================
%define PROT_NONE       0x0
%define PROT_READ       0x1
%define PROT_WRITE      0x2
%define PROT_EXEC       0x4

%define MAP_SHARED      0x01
%define MAP_PRIVATE     0x02
%define MAP_FIXED       0x10
%define MAP_ANONYMOUS   0x20
%define MAP_ANON        MAP_ANONYMOUS

; ==============================================================================
; Fcntl Commands
; ==============================================================================
%define F_DUPFD         0
%define F_GETFD         1
%define F_SETFD         2
%define F_GETFL         3
%define F_SETFL         4
%define F_GETLK         5
%define F_SETLK         6
%define F_SETLKW        7
%define F_DUPFD_CLOEXEC 1030

%define FD_CLOEXEC      1

; ==============================================================================
; Resource Limits
; ==============================================================================
%define RLIMIT_CPU      0
%define RLIMIT_FSIZE    1
%define RLIMIT_DATA     2
%define RLIMIT_STACK    3
%define RLIMIT_CORE     4
%define RLIMIT_RSS      5
%define RLIMIT_NPROC    6
%define RLIMIT_NOFILE   7
%define RLIMIT_MEMLOCK  8
%define RLIMIT_AS       9

%define RLIM_INFINITY   (~0)

; ==============================================================================
; Clock IDs
; ==============================================================================
%define CLOCK_REALTIME          0
%define CLOCK_MONOTONIC         1
%define CLOCK_PROCESS_CPUTIME   2
%define CLOCK_THREAD_CPUTIME    3
%define CLOCK_MONOTONIC_RAW     4
%define CLOCK_REALTIME_COARSE   5
%define CLOCK_MONOTONIC_COARSE  6
%define CLOCK_BOOTTIME          7

; ==============================================================================
; Process/File Descriptor Limits
; ==============================================================================
%define MAX_FD_PER_PROCESS      256
%define MAX_PATH                4096
%define MAX_FILENAME            255
%define PIPE_BUF                4096

; ==============================================================================
; Structure Sizes and Offsets
; ==============================================================================

; struct stat
STAT_DEV            equ 0           ; dev_t (8 bytes)
STAT_INO            equ 8           ; ino_t (8 bytes)
STAT_NLINK          equ 16          ; nlink_t (8 bytes)
STAT_MODE           equ 24          ; mode_t (4 bytes)
STAT_UID            equ 28          ; uid_t (4 bytes)
STAT_GID            equ 32          ; gid_t (4 bytes)
STAT_PAD0           equ 36          ; padding (4 bytes)
STAT_RDEV           equ 40          ; dev_t (8 bytes)
STAT_SIZE           equ 48          ; off_t (8 bytes)
STAT_BLKSIZE        equ 56          ; blksize_t (8 bytes)
STAT_BLOCKS         equ 64          ; blkcnt_t (8 bytes)
STAT_ATIME          equ 72          ; timespec (16 bytes)
STAT_MTIME          equ 88          ; timespec (16 bytes)
STAT_CTIME          equ 104         ; timespec (16 bytes)
STAT_SIZE_TOTAL     equ 144

; struct timespec
TIMESPEC_SEC        equ 0           ; time_t (8 bytes)
TIMESPEC_NSEC       equ 8           ; long (8 bytes)
TIMESPEC_SIZE       equ 16

; struct timeval
TIMEVAL_SEC         equ 0           ; time_t (8 bytes)
TIMEVAL_USEC        equ 8           ; suseconds_t (8 bytes)
TIMEVAL_SIZE        equ 16

; struct sigaction
SIGACTION_HANDLER   equ 0           ; handler (8 bytes)
SIGACTION_FLAGS     equ 8           ; flags (8 bytes)
SIGACTION_RESTORER  equ 16          ; restorer (8 bytes)
SIGACTION_MASK      equ 24          ; mask (128 bytes for 1024 signals)
SIGACTION_SIZE      equ 152

; struct utsname
UTSNAME_SYSNAME     equ 0           ; 65 bytes
UTSNAME_NODENAME    equ 65          ; 65 bytes
UTSNAME_RELEASE     equ 130         ; 65 bytes
UTSNAME_VERSION     equ 195         ; 65 bytes
UTSNAME_MACHINE     equ 260         ; 65 bytes
UTSNAME_DOMAINNAME  equ 325         ; 65 bytes
UTSNAME_SIZE        equ 390

; struct rusage
RUSAGE_UTIME        equ 0           ; timeval (16 bytes)
RUSAGE_STIME        equ 16          ; timeval (16 bytes)
RUSAGE_MAXRSS       equ 32          ; long (8 bytes)
RUSAGE_SIZE         equ 144

; struct rlimit
RLIMIT_CUR          equ 0           ; rlim_t (8 bytes)
RLIMIT_MAX          equ 8           ; rlim_t (8 bytes)
RLIMIT_SIZE         equ 16

; struct dirent
DIRENT_INO          equ 0           ; ino_t (8 bytes)
DIRENT_OFF          equ 8           ; off_t (8 bytes)
DIRENT_RECLEN       equ 16          ; unsigned short (2 bytes)
DIRENT_TYPE         equ 18          ; unsigned char (1 byte)
DIRENT_NAME         equ 19          ; char[] (variable)

; Directory entry types
%define DT_UNKNOWN      0
%define DT_FIFO         1
%define DT_CHR          2
%define DT_DIR          4
%define DT_BLK          6
%define DT_REG          8
%define DT_LNK          10
%define DT_SOCK         12
%define DT_WHT          14

%endif ; POSIX_INC
