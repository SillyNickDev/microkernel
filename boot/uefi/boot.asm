; ==============================================================================
; MicroKernel - UEFI Boot Application
; boot/uefi/boot.asm
;
; UEFI application that loads and starts the kernel
; Compiled as a PE32+ executable
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; PE32+ Header for UEFI
; ==============================================================================
section .header

; DOS Header
dos_header:
    db 'MZ'                         ; DOS magic
    times 58 db 0                   ; DOS header padding
    dd pe_header - $$               ; PE header offset at 0x3C

; PE Header
align 8
pe_header:
    db 'PE', 0, 0                   ; PE signature

; COFF Header
coff_header:
    dw 0x8664                       ; Machine: x86_64
    dw 3                            ; Number of sections
    dd 0                            ; Timestamp
    dd 0                            ; Symbol table pointer
    dd 0                            ; Number of symbols
    dw optional_header_end - optional_header  ; Optional header size
    dw 0x0206                       ; Characteristics: executable, large address aware

; Optional Header (PE32+)
optional_header:
    dw 0x020B                       ; Magic: PE32+
    db 0                            ; Major linker version
    db 0                            ; Minor linker version
    dd code_size                    ; Size of code
    dd data_size                    ; Size of initialized data
    dd 0                            ; Size of uninitialized data
    dd efi_main - image_base        ; Entry point RVA
    dd code_section - image_base    ; Base of code

    ; Windows-specific fields (PE32+)
    dq image_base                   ; Image base
    dd 0x1000                       ; Section alignment
    dd 0x200                        ; File alignment
    dw 0                            ; Major OS version
    dw 0                            ; Minor OS version
    dw 0                            ; Major image version
    dw 0                            ; Minor image version
    dw 0                            ; Major subsystem version
    dw 0                            ; Minor subsystem version
    dd 0                            ; Win32 version
    dd image_end - image_base       ; Size of image
    dd header_end - image_base      ; Size of headers
    dd 0                            ; Checksum
    dw 10                           ; Subsystem: EFI Application
    dw 0                            ; DLL characteristics
    dq 0x10000                      ; Stack reserve
    dq 0x10000                      ; Stack commit
    dq 0x10000                      ; Heap reserve
    dq 0x10000                      ; Heap commit
    dd 0                            ; Loader flags
    dd 16                           ; Number of RVA and sizes

    ; Data directories (all zeros except for relocation)
    times 5 dq 0                    ; Export, Import, Resource, Exception, Certificate
    dq 0                            ; Base relocation (none needed for position-dependent)
    times 9 dq 0                    ; Debug, Architecture, Global Ptr, TLS, Load Config, etc.
optional_header_end:

; Section Headers
section_headers:
    ; .text section
    db '.text', 0, 0, 0             ; Name
    dd code_size                    ; Virtual size
    dd code_section - image_base    ; Virtual address
    dd code_size                    ; Size of raw data
    dd code_section - image_base    ; Pointer to raw data
    dd 0                            ; Pointer to relocations
    dd 0                            ; Pointer to line numbers
    dw 0                            ; Number of relocations
    dw 0                            ; Number of line numbers
    dd 0x60000020                   ; Characteristics: code, execute, read

    ; .data section
    db '.data', 0, 0, 0
    dd data_size
    dd data_section - image_base
    dd data_size
    dd data_section - image_base
    dd 0
    dd 0
    dw 0
    dw 0
    dd 0xC0000040                   ; Characteristics: initialized data, read, write

    ; .rodata section
    db '.rodata', 0
    dd rodata_size
    dd rodata_section - image_base
    dd rodata_size
    dd rodata_section - image_base
    dd 0
    dd 0
    dw 0
    dw 0
    dd 0x40000040                   ; Characteristics: initialized data, read

align 0x200
header_end:

; ==============================================================================
; UEFI Protocol GUIDs
; ==============================================================================
EFI_LOADED_IMAGE_PROTOCOL_GUID:
    dd 0x5B1B31A1
    dw 0x9562
    dw 0x11d2
    db 0x8E, 0x3F, 0x00, 0xA0, 0xC9, 0x69, 0x72, 0x3B

EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID:
    dd 0x0964e5b22
    dw 0x6459
    dw 0x11d2
    db 0x8e, 0x39, 0x00, 0xa0, 0xc9, 0x69, 0x72, 0x3b

EFI_GRAPHICS_OUTPUT_PROTOCOL_GUID:
    dd 0x9042a9de
    dw 0x23dc
    dw 0x4a38
    db 0x96, 0xfb, 0x7a, 0xde, 0xd0, 0x80, 0x51, 0x6a

; ==============================================================================
; Code Section
; ==============================================================================
section .text
align 0x1000
code_section:

image_base equ 0x10000000           ; Default load address

; ==============================================================================
; EFI Main Entry Point
; RCX = EFI_HANDLE (ImageHandle)
; RDX = EFI_SYSTEM_TABLE*
; ==============================================================================
global efi_main
efi_main:
    ; Save parameters
    push rbx
    push rsi
    push rdi
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 0x40                   ; Shadow space + alignment

    mov [image_handle], rcx
    mov [system_table], rdx

    ; Get Boot Services and Runtime Services
    mov rax, [rdx + 96]             ; EFI_SYSTEM_TABLE.BootServices
    mov [boot_services], rax

    mov rax, [rdx + 88]             ; EFI_SYSTEM_TABLE.RuntimeServices
    mov [runtime_services], rax

    ; Clear screen
    mov rax, [system_table]
    mov rax, [rax + 64]             ; ConOut
    mov [con_out], rax
    mov rcx, rax
    mov rax, [rcx]                  ; Protocol interface
    call [rax + 8]                  ; ClearScreen

    ; Print welcome message
    lea rdx, [welcome_msg]
    call print_string

    ; Get memory map
    call get_memory_map
    test rax, rax
    jnz .error

    ; Print memory map info
    lea rdx, [memmap_msg]
    call print_string

    ; Allocate memory for kernel
    call allocate_kernel_memory
    test rax, rax
    jnz .error

    ; Try to load kernel from disk
    call load_kernel_file
    test rax, rax
    jnz .no_kernel_file

    ; Kernel loaded, set up for long mode
    jmp .prepare_kernel

.no_kernel_file:
    ; No kernel file found, use embedded kernel
    lea rdx, [no_kernel_msg]
    call print_string

.prepare_kernel:
    ; Set up page tables (UEFI already in long mode, but we want our own)
    lea rdx, [preparing_msg]
    call print_string

    ; Exit Boot Services
    call exit_boot_services
    test rax, rax
    jnz .exit_error

    ; Now we're on our own - no more UEFI services!
    ; Set up our own page tables and jump to kernel

    ; Set up kernel stack
    mov rsp, 0x90000

    ; Jump to kernel
    mov rax, KERNEL_PHYS_BASE
    jmp rax

.error:
    lea rdx, [error_msg]
    call print_string
    jmp .halt

.exit_error:
    lea rdx, [exit_error_msg]
    call print_string

.halt:
    cli
    hlt
    jmp .halt

; ==============================================================================
; Print String (UEFI)
; RDX = pointer to UTF-16 string
; ==============================================================================
print_string:
    push rcx
    push rax

    mov rcx, [con_out]
    mov rax, [rcx]                  ; Protocol interface
    call [rax + 16]                 ; OutputString

    pop rax
    pop rcx
    ret

; ==============================================================================
; Get Memory Map
; Returns 0 on success, non-zero on error
; ==============================================================================
get_memory_map:
    push rbx
    push rsi
    push rdi
    sub rsp, 0x40

    ; Get memory map size first
    lea rcx, [mmap_size]
    mov qword [rcx], 0
    xor rdx, rdx                    ; MemoryMap = NULL
    lea r8, [mmap_key]
    lea r9, [mmap_desc_size]
    mov rax, [rsp + 0x40]
    lea rax, [mmap_desc_ver]
    mov [rsp + 0x20], rax

    mov rax, [boot_services]
    call [rax + 56]                 ; GetMemoryMap

    ; Allocate buffer for memory map
    mov rcx, 0                      ; AllocateAnyPages
    mov rdx, 2                      ; EfiLoaderData
    mov r8, [mmap_size]
    add r8, 0x1000                  ; Add extra space
    shr r8, 12                      ; Convert to pages
    inc r8
    lea r9, [mmap_buffer]

    mov rax, [boot_services]
    call [rax + 40]                 ; AllocatePages
    test rax, rax
    jnz .error

    ; Get actual memory map
    mov rcx, [mmap_size]
    add rcx, 0x1000
    mov [mmap_size], rcx
    lea rcx, [mmap_size]
    mov rdx, [mmap_buffer]
    lea r8, [mmap_key]
    lea r9, [mmap_desc_size]
    lea rax, [mmap_desc_ver]
    mov [rsp + 0x20], rax

    mov rax, [boot_services]
    call [rax + 56]                 ; GetMemoryMap
    test rax, rax
    jnz .error

    xor rax, rax                    ; Success
    jmp .done

.error:
    mov rax, 1

.done:
    add rsp, 0x40
    pop rdi
    pop rsi
    pop rbx
    ret

; ==============================================================================
; Allocate Memory for Kernel
; ==============================================================================
allocate_kernel_memory:
    push rbx
    sub rsp, 0x30

    ; Allocate pages at KERNEL_PHYS_BASE
    mov rcx, 2                      ; AllocateAddress
    mov rdx, 2                      ; EfiLoaderData
    mov r8, 256                     ; 256 pages = 1MB
    lea r9, [kernel_addr]
    mov qword [r9], KERNEL_PHYS_BASE

    mov rax, [boot_services]
    call [rax + 40]                 ; AllocatePages

    add rsp, 0x30
    pop rbx
    ret

; ==============================================================================
; Load Kernel from File
; ==============================================================================
load_kernel_file:
    push rbx
    push rsi
    push rdi
    sub rsp, 0x50

    ; Get Loaded Image Protocol
    mov rcx, [image_handle]
    lea rdx, [EFI_LOADED_IMAGE_PROTOCOL_GUID]
    lea r8, [loaded_image]

    mov rax, [boot_services]
    call [rax + 192]                ; HandleProtocol
    test rax, rax
    jnz .error

    ; Get device handle from loaded image
    mov rax, [loaded_image]
    mov rax, [rax + 24]             ; DeviceHandle
    mov [device_handle], rax

    ; Get Simple File System Protocol
    mov rcx, [device_handle]
    lea rdx, [EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID]
    lea r8, [file_system]

    mov rax, [boot_services]
    call [rax + 192]                ; HandleProtocol
    test rax, rax
    jnz .error

    ; Open volume (root directory)
    mov rcx, [file_system]
    lea rdx, [root_dir]
    mov rax, [rcx]
    call [rax + 8]                  ; OpenVolume
    test rax, rax
    jnz .error

    ; Open kernel file
    mov rcx, [root_dir]
    lea rdx, [kernel_file]
    lea r8, [kernel_filename]
    mov r9, 1                       ; EFI_FILE_MODE_READ
    mov qword [rsp + 0x20], 0       ; Attributes

    mov rax, [rcx]
    call [rax + 8]                  ; Open
    test rax, rax
    jnz .no_file

    ; Get file size
    ; ... (simplified - would need GetInfo)

    ; Read kernel file
    mov rcx, [kernel_file]
    lea rdx, [kernel_size]
    mov qword [rdx], 0x100000       ; Max 1MB
    mov r8, KERNEL_PHYS_BASE

    mov rax, [rcx]
    call [rax + 32]                 ; Read
    test rax, rax
    jnz .error

    ; Close file
    mov rcx, [kernel_file]
    mov rax, [rcx]
    call [rax + 16]                 ; Close

    xor rax, rax
    jmp .done

.no_file:
    mov rax, 2                      ; File not found
    jmp .done

.error:
    mov rax, 1

.done:
    add rsp, 0x50
    pop rdi
    pop rsi
    pop rbx
    ret

; ==============================================================================
; Exit Boot Services
; ==============================================================================
exit_boot_services:
    push rbx
    sub rsp, 0x30

.retry:
    ; Get fresh memory map (required before ExitBootServices)
    lea rcx, [mmap_size]
    mov qword [rcx], 0x10000
    mov rdx, [mmap_buffer]
    lea r8, [mmap_key]
    lea r9, [mmap_desc_size]
    lea rax, [mmap_desc_ver]
    mov [rsp + 0x20], rax

    mov rax, [boot_services]
    call [rax + 56]                 ; GetMemoryMap
    test rax, rax
    jnz .error

    ; Exit Boot Services
    mov rcx, [image_handle]
    mov rdx, [mmap_key]

    mov rax, [boot_services]
    call [rax + 232]                ; ExitBootServices
    test rax, rax
    jnz .retry                      ; Memory map may have changed

    xor rax, rax
    jmp .done

.error:
    mov rax, 1

.done:
    add rsp, 0x30
    pop rbx
    ret

code_end:
code_size equ code_end - code_section

; ==============================================================================
; Data Section
; ==============================================================================
section .data
align 0x1000
data_section:

; UEFI handles and pointers
image_handle:       dq 0
system_table:       dq 0
boot_services:      dq 0
runtime_services:   dq 0
con_out:            dq 0

; File system handles
loaded_image:       dq 0
device_handle:      dq 0
file_system:        dq 0
root_dir:           dq 0
kernel_file:        dq 0

; Memory map data
mmap_buffer:        dq 0
mmap_size:          dq 0x10000
mmap_key:           dq 0
mmap_desc_size:     dq 0
mmap_desc_ver:      dd 0

; Kernel info
kernel_addr:        dq KERNEL_PHYS_BASE
kernel_size:        dq 0

data_end:
data_size equ data_end - data_section

; ==============================================================================
; Read-Only Data Section (Strings in UTF-16)
; ==============================================================================
section .rodata
align 0x1000
rodata_section:

welcome_msg:
    dw 'M', 'i', 'c', 'r', 'o', 'K', 'e', 'r', 'n', 'e', 'l', ' '
    dw 'U', 'E', 'F', 'I', ' ', 'B', 'o', 'o', 't', 13, 10, 0

memmap_msg:
    dw 'M', 'e', 'm', 'o', 'r', 'y', ' ', 'm', 'a', 'p', ' ', 'o', 'b', 't', 'a', 'i', 'n', 'e', 'd', 13, 10, 0

no_kernel_msg:
    dw 'K', 'e', 'r', 'n', 'e', 'l', ' ', 'f', 'i', 'l', 'e', ' ', 'n', 'o', 't', ' ', 'f', 'o', 'u', 'n', 'd', 13, 10, 0

preparing_msg:
    dw 'P', 'r', 'e', 'p', 'a', 'r', 'i', 'n', 'g', ' ', 't', 'o', ' ', 'l', 'a', 'u', 'n', 'c', 'h', ' ', 'k', 'e', 'r', 'n', 'e', 'l', '.', '.', '.', 13, 10, 0

error_msg:
    dw 'E', 'R', 'R', 'O', 'R', '!', 13, 10, 0

exit_error_msg:
    dw 'F', 'a', 'i', 'l', 'e', 'd', ' ', 't', 'o', ' ', 'e', 'x', 'i', 't', ' ', 'b', 'o', 'o', 't', ' ', 's', 'e', 'r', 'v', 'i', 'c', 'e', 's', 13, 10, 0

kernel_filename:
    dw '\', 'k', 'e', 'r', 'n', 'e', 'l', '.', 'b', 'i', 'n', 0

rodata_end:
rodata_size equ rodata_end - rodata_section

align 0x1000
image_end:
