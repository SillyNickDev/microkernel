; ==============================================================================
; MicroKernel - BIOS Stage 1 Bootloader (MBR)
; boot/bios/stage1.asm
;
; This is the first code executed on BIOS boot. It fits in 512 bytes (MBR)
; and loads Stage 2 from disk.
; ==============================================================================

[BITS 16]
[ORG 0x7C00]

; ==============================================================================
; Constants
; ==============================================================================
STAGE2_SEGMENT      equ 0x0000
STAGE2_OFFSET       equ 0x7E00      ; Load stage2 right after MBR
STAGE2_SECTORS      equ 64          ; Load 64 sectors (32KB) for stage2
STAGE2_START_LBA    equ 1           ; Stage2 starts at LBA 1

; ==============================================================================
; Entry Point
; ==============================================================================
start:
    ; Set up segments
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00          ; Stack grows down from bootloader
    sti

    ; Save boot drive number
    mov [boot_drive], dl

    ; Clear screen
    mov ax, 0x0003
    int 0x10

    ; Print welcome message
    mov si, msg_booting
    call print_string

    ; Load Stage 2 bootloader
    call load_stage2
    jc .disk_error

    ; Jump to Stage 2
    mov si, msg_jump
    call print_string

    mov dl, [boot_drive]    ; Pass boot drive to stage2
    jmp STAGE2_SEGMENT:STAGE2_OFFSET

.disk_error:
    mov si, msg_disk_error
    call print_string
    jmp halt

; ==============================================================================
; Load Stage 2 using LBA (INT 13h extensions)
; ==============================================================================
load_stage2:
    ; First check if LBA extensions are available
    mov ah, 0x41
    mov bx, 0x55AA
    mov dl, [boot_drive]
    int 0x13
    jc .no_lba_support

    ; Load using LBA
    mov si, dap
    mov ah, 0x42
    mov dl, [boot_drive]
    int 0x13
    ret

.no_lba_support:
    ; Fall back to CHS mode
    ; Convert LBA to CHS (assuming standard geometry)
    mov ax, STAGE2_START_LBA
    xor dx, dx
    mov bx, 18              ; Sectors per track
    div bx
    inc dl                  ; Sector (1-based)
    mov cl, dl              ; Sector number
    xor dx, dx
    mov bx, 2               ; Heads
    div bx
    mov ch, al              ; Cylinder
    mov dh, dl              ; Head

    ; Read sectors
    mov al, STAGE2_SECTORS
    mov ah, 0x02
    mov bx, STAGE2_OFFSET
    mov dl, [boot_drive]
    int 0x13
    ret

; ==============================================================================
; Print null-terminated string
; SI = string address
; ==============================================================================
print_string:
    pusha
.loop:
    lodsb
    test al, al
    jz .done
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp .loop
.done:
    popa
    ret

; ==============================================================================
; Halt the system
; ==============================================================================
halt:
    cli
    hlt
    jmp halt

; ==============================================================================
; Data
; ==============================================================================
boot_drive:     db 0

; Disk Address Packet for LBA read
align 4
dap:
    db 0x10                     ; Size of DAP
    db 0                        ; Reserved
    dw STAGE2_SECTORS           ; Number of sectors
    dw STAGE2_OFFSET            ; Offset
    dw STAGE2_SEGMENT           ; Segment
    dq STAGE2_START_LBA         ; Starting LBA

; Messages
msg_booting:    db "MicroKernel Stage1", 13, 10, 0
msg_jump:       db "Loading Stage2...", 13, 10, 0
msg_disk_error: db "Disk Error!", 13, 10, 0

; ==============================================================================
; Padding and Boot Signature
; ==============================================================================
times 510 - ($ - $$) db 0
dw 0xAA55                       ; Boot signature
