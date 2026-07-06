[BITS 16]
[ORG 0x7E00]

%include "include/macros.inc"

stage2_start:
    mov si, msg_stage2
    call print_string
    mov si, msg_done
    call print_string
    jmp halt16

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

halt16:
    cli
    hlt
    jmp halt16

msg_stage2: db "Stage2 loaded", 13, 10, 0
msg_done: db "Minimal boot stub active", 13, 10, 0
