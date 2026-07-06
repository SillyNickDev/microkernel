; ==============================================================================
; MicroKernel - CPU Feature Discovery
; kernel/cpu.asm
;
; Probes basic x86_64 CPU capabilities via CPUID and exposes a small feature
; report for boot-time diagnostics.
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global cpu_init
global cpu_get_feature_flags
global cpu_get_vendor_string
global cpu_get_brand_string
global cpu_vendor_string
global cpu_brand_string

; ==============================================================================
; Constants
; ==============================================================================
CPU_VENDOR_LENGTH equ 12
CPU_BRAND_LENGTH equ 48

; ==============================================================================
; CPU Initialization
; ==============================================================================
section .text

cpu_init:
    push rbx
    push rcx
    push rdx

    ; Basic vendor identification
    mov eax, 0x00000000
    cpuid
    mov [cpu_vendor_0], ebx
    mov [cpu_vendor_4], edx
    mov [cpu_vendor_8], ecx

    ; Populate vendor string bytes
    mov eax, [cpu_vendor_0]
    mov [cpu_vendor_string + 0x00], eax
    mov eax, [cpu_vendor_4]
    mov [cpu_vendor_string + 0x04], eax
    mov eax, [cpu_vendor_8]
    mov [cpu_vendor_string + 0x08], eax

    ; Extended brand string
    mov eax, 0x80000002
    cpuid
    mov [cpu_brand + 0x00], eax
    mov [cpu_brand + 0x04], ebx
    mov [cpu_brand + 0x08], ecx
    mov [cpu_brand + 0x0C], edx

    mov eax, 0x80000003
    cpuid
    mov [cpu_brand + 0x10], eax
    mov [cpu_brand + 0x14], ebx
    mov [cpu_brand + 0x18], ecx
    mov [cpu_brand + 0x1C], edx

    mov eax, 0x80000004
    cpuid
    mov [cpu_brand + 0x20], eax
    mov [cpu_brand + 0x24], ebx
    mov [cpu_brand + 0x28], ecx
    mov [cpu_brand + 0x2C], edx

    ; Copy brand string bytes into the export buffer
    lea rdi, [cpu_brand_string]
    lea rsi, [cpu_brand]
    mov rcx, 48
    rep movsb

    ; Feature flags
    mov eax, 0x00000001
    cpuid
    mov [cpu_features_1_eax], eax
    mov [cpu_features_1_ebx], ebx
    mov [cpu_features_1_ecx], ecx
    mov [cpu_features_1_edx], edx

    ; Extended feature flags
    mov eax, 0x80000001
    cpuid
    mov [cpu_features_7_eax], eax
    mov [cpu_features_7_ebx], ebx
    mov [cpu_features_7_ecx], ecx
    mov [cpu_features_7_edx], edx

    ; Enable modern CPU features when available
    mov eax, [cpu_features_1_ecx]
    test eax, 0x00000001        ; SSE3
    jz .skip_fxsr
    mov eax, cr4
    or eax, CR4_OSFXSR | CR4_OSXMMEXCPT
    mov cr4, eax

.skip_fxsr:
    mov eax, [cpu_features_7_edx]
    test eax, (1 << 20)         ; NX bit
    jz .skip_nx
    mov ecx, MSR_EFER
    rdmsr
    or eax, EFER_NXE
    wrmsr

.skip_nx:
    mov eax, [cpu_features_1_ecx]
    test eax, (1 << 26)         ; XSAVE
    jz .skip_xsave
    mov eax, cr4
    or eax, CR4_OSXSAVE
    mov cr4, eax

.skip_xsave:
    ; Null terminate vendor/brand strings
    mov byte [cpu_vendor_string + CPU_VENDOR_LENGTH], 0
    mov byte [cpu_brand_string + CPU_BRAND_LENGTH - 1], 0

    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Return feature flags in RAX
; ==============================================================================
cpu_get_feature_flags:
    mov eax, [cpu_features_1_edx]
    ret

; ==============================================================================
; Return vendor string pointer in RAX
; ==============================================================================
cpu_get_vendor_string:
    lea rax, [cpu_vendor_string]
    ret

; ==============================================================================
; Return brand string pointer in RAX
; ==============================================================================
cpu_get_brand_string:
    lea rax, [cpu_brand_string]
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

cpu_vendor_string:
    db 0,0,0,0,0,0,0,0,0,0,0,0,0
cpu_brand_string:
    db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0

cpu_vendor_0: dd 0
cpu_vendor_4: dd 0
cpu_vendor_8: dd 0
cpu_brand:    times 48 db 0
cpu_features_1_eax: dd 0
cpu_features_1_ebx: dd 0
cpu_features_1_ecx: dd 0
cpu_features_1_edx: dd 0
cpu_features_7_eax: dd 0
cpu_features_7_ebx: dd 0
cpu_features_7_ecx: dd 0
cpu_features_7_edx: dd 0
