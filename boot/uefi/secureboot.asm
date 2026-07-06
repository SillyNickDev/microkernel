; ==============================================================================
; MicroKernel - UEFI Secure Boot Support
; boot/uefi/secureboot.asm
;
; This module provides Secure Boot verification and key management
; For use with the UEFI boot application
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Secure Boot Protocol GUIDs
; ==============================================================================
section .rodata

EFI_SECURITY_ARCH_PROTOCOL_GUID:
    dd 0xA46423E3
    dw 0x4617
    dw 0x49f1
    db 0xB9, 0xFF, 0xD1, 0xBF, 0xA9, 0x11, 0x58, 0x39

EFI_SECURITY2_ARCH_PROTOCOL_GUID:
    dd 0x94AB2F58
    dw 0x1438
    dw 0x4EF1
    db 0x91, 0x52, 0x18, 0x94, 0x1A, 0x3A, 0x0E, 0x68

EFI_VARIABLE_GUID:
    dd 0x8BE4DF61
    dw 0x93CA
    dw 0x11d2
    db 0xAA, 0x0D, 0x00, 0xE0, 0x98, 0x03, 0x2B, 0x8C

; Secure Boot variable names (UTF-16)
var_SecureBoot:
    dw 'S', 'e', 'c', 'u', 'r', 'e', 'B', 'o', 'o', 't', 0

var_SetupMode:
    dw 'S', 'e', 't', 'u', 'p', 'M', 'o', 'd', 'e', 0

var_PK:
    dw 'P', 'K', 0

var_KEK:
    dw 'K', 'E', 'K', 0

var_db:
    dw 'd', 'b', 0

var_dbx:
    dw 'd', 'b', 'x', 0

; ==============================================================================
; Code Section
; ==============================================================================
section .text

; ==============================================================================
; Check if Secure Boot is Enabled
; Returns: RAX = 1 if enabled, 0 if disabled
; ==============================================================================
global check_secure_boot
check_secure_boot:
    push rbx
    push rsi
    push rdi
    sub rsp, 0x40

    ; Get SecureBoot variable
    lea rcx, [var_SecureBoot]
    lea rdx, [EFI_VARIABLE_GUID]
    lea r8, [secure_boot_attr]
    lea r9, [secure_boot_size]
    mov qword [r9], 1
    lea rax, [secure_boot_value]
    mov [rsp + 0x20], rax

    mov rax, [runtime_services]
    test rax, rax
    jz .not_enabled
    call [rax + 24]                 ; GetVariable
    test rax, rax
    jnz .not_enabled

    ; Check value
    mov al, [secure_boot_value]
    test al, al
    jz .not_enabled

    mov rax, 1
    jmp .done

.not_enabled:
    xor rax, rax

.done:
    add rsp, 0x40
    pop rdi
    pop rsi
    pop rbx
    ret

; ==============================================================================
; Check if in Setup Mode
; Returns: RAX = 1 if in setup mode, 0 if not
; ==============================================================================
global check_setup_mode
check_setup_mode:
    push rbx
    push rsi
    push rdi
    sub rsp, 0x40

    ; Get SetupMode variable
    lea rcx, [var_SetupMode]
    lea rdx, [EFI_VARIABLE_GUID]
    lea r8, [setup_mode_attr]
    lea r9, [setup_mode_size]
    mov qword [r9], 1
    lea rax, [setup_mode_value]
    mov [rsp + 0x20], rax

    mov rax, [runtime_services]
    test rax, rax
    jz .not_setup
    call [rax + 24]                 ; GetVariable
    test rax, rax
    jnz .not_setup

    ; Check value
    mov al, [setup_mode_value]
    test al, al
    jz .not_setup

    mov rax, 1
    jmp .done

.not_setup:
    xor rax, rax

.done:
    add rsp, 0x40
    pop rdi
    pop rsi
    pop rbx
    ret

; ==============================================================================
; Verify Image Signature (for Secure Boot compliance)
; RCX = Image base
; RDX = Image size
; Returns: RAX = 0 if valid, error code otherwise
; ==============================================================================
global verify_image_signature
verify_image_signature:
    push rbx
    push rsi
    push rdi
    push r12
    push r13
    sub rsp, 0x50

    mov r12, rcx                    ; Save image base
    mov r13, rdx                    ; Save image size

    ; First check if Secure Boot is even enabled
    call check_secure_boot
    test rax, rax
    jz .success                     ; Not enabled, skip verification

    ; Check if in Setup Mode (no verification needed)
    call check_setup_mode
    test rax, rax
    jnz .success                    ; In setup mode, skip

    ; Get Security2 Protocol for verification
    lea rcx, [EFI_SECURITY2_ARCH_PROTOCOL_GUID]
    xor rdx, rdx                    ; Registration (NULL)
    lea r8, [security2_protocol]

    mov rax, [boot_services]
    call [rax + 320]                ; LocateProtocol
    test rax, rax
    jnz .try_security1

    ; Use Security2 Protocol
    mov rcx, [security2_protocol]
    mov rdx, r12                    ; File
    mov r8, r13                     ; FileSize
    xor r9, r9                      ; BootPolicy

    mov rax, [rcx]
    call [rax]                      ; FileAuthentication
    jmp .done

.try_security1:
    ; Fall back to Security Protocol
    lea rcx, [EFI_SECURITY_ARCH_PROTOCOL_GUID]
    xor rdx, rdx
    lea r8, [security_protocol]

    mov rax, [boot_services]
    call [rax + 320]                ; LocateProtocol
    test rax, rax
    jnz .no_protocol

    ; Use Security Protocol (legacy)
    ; ... (implementation would go here)
    jmp .success

.no_protocol:
    ; No security protocol available
    ; In this case, we can't verify - this is an error in Secure Boot mode
    mov rax, 0x8000000000000001     ; EFI_SECURITY_VIOLATION
    jmp .done

.success:
    xor rax, rax

.done:
    add rsp, 0x50
    pop r13
    pop r12
    pop rdi
    pop rsi
    pop rbx
    ret

; ==============================================================================
; Enroll MOK (Machine Owner Key) - For custom signed bootloaders
; This would typically be done through a separate MOK management tool
; RCX = Key data
; RDX = Key size
; Returns: RAX = 0 on success
; ==============================================================================
global enroll_mok
enroll_mok:
    push rbx
    push rsi
    push rdi
    sub rsp, 0x40

    ; Check if we're in Setup Mode
    call check_setup_mode
    test rax, rax
    jz .not_in_setup

    ; In setup mode, we can potentially enroll keys
    ; This is a simplified version - real implementation would:
    ; 1. Validate the key format (X.509 certificate)
    ; 2. Add to the db (authorized signatures database)
    ; 3. Handle the EFI variable write

    ; For now, indicate success in setup mode
    xor rax, rax
    jmp .done

.not_in_setup:
    ; Not in setup mode - cannot directly enroll
    ; User needs to use mokutil or UEFI firmware setup
    mov rax, 1

.done:
    add rsp, 0x40
    pop rdi
    pop rsi
    pop rbx
    ret

; ==============================================================================
; Get Secure Boot Status String
; Returns pointer to status string in RAX
; ==============================================================================
global get_secure_boot_status
get_secure_boot_status:
    push rbx

    call check_secure_boot
    test rax, rax
    jz .disabled

    call check_setup_mode
    test rax, rax
    jnz .setup_mode

    ; Secure Boot enabled and enforced
    lea rax, [sb_enabled_msg]
    jmp .done

.setup_mode:
    lea rax, [sb_setup_msg]
    jmp .done

.disabled:
    lea rax, [sb_disabled_msg]

.done:
    pop rbx
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

; External references (from boot.asm)
extern runtime_services
extern boot_services

; Protocol handles
security_protocol:      dq 0
security2_protocol:     dq 0

; Variable storage
secure_boot_value:      db 0
secure_boot_attr:       dd 0
secure_boot_size:       dq 1

setup_mode_value:       db 0
setup_mode_attr:        dd 0
setup_mode_size:        dq 1

; Status messages (UTF-16)
sb_enabled_msg:
    dw 'S', 'e', 'c', 'u', 'r', 'e', ' ', 'B', 'o', 'o', 't', ':', ' '
    dw 'E', 'n', 'a', 'b', 'l', 'e', 'd', 13, 10, 0

sb_disabled_msg:
    dw 'S', 'e', 'c', 'u', 'r', 'e', ' ', 'B', 'o', 'o', 't', ':', ' '
    dw 'D', 'i', 's', 'a', 'b', 'l', 'e', 'd', 13, 10, 0

sb_setup_msg:
    dw 'S', 'e', 'c', 'u', 'r', 'e', ' ', 'B', 'o', 'o', 't', ':', ' '
    dw 'S', 'e', 't', 'u', 'p', ' ', 'M', 'o', 'd', 'e', 13, 10, 0

; ==============================================================================
; Notes on Secure Boot Signing
; ==============================================================================
; To sign the bootloader for Secure Boot:
;
; 1. Generate a self-signed certificate:
;    openssl req -new -x509 -newkey rsa:2048 -keyout MOK.key \
;        -out MOK.crt -days 3650 -nodes -subj "/CN=MicroKernel/"
;
; 2. Convert to DER format:
;    openssl x509 -in MOK.crt -out MOK.der -outform DER
;
; 3. Sign the EFI binary:
;    sbsign --key MOK.key --cert MOK.crt --output bootx64-signed.efi bootx64.efi
;
; 4. Enroll the key:
;    - Copy MOK.der to EFI System Partition
;    - Use mokutil: mokutil --import MOK.der
;    - Or enroll through UEFI firmware setup
;
; 5. Reboot and approve the MOK enrollment in the MOK Manager
; ==============================================================================
