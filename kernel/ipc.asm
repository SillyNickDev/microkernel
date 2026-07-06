; ==============================================================================
; MicroKernel - Inter-Process Communication (IPC)
; kernel/ipc.asm
;
; Provides message-passing IPC for the microkernel architecture
; Supports synchronous and asynchronous message passing
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global ipc_init
global ipc_send
global ipc_recv
global ipc_create_channel
global ipc_destroy_channel

; ==============================================================================
; External References
; ==============================================================================
extern get_current_task
extern get_current_pid
extern task_sleep
extern task_wake
extern kmalloc
extern kfree

; ==============================================================================
; IPC Constants
; ==============================================================================
MAX_MESSAGE_SIZE        equ 4096
MAX_CHANNELS            equ 256
MAX_QUEUE_SIZE          equ 16

; Message structure
MSG_SENDER              equ 0           ; Sender PID
MSG_SIZE                equ 4           ; Message size
MSG_DATA                equ 8           ; Message data starts here

; Channel structure
CHAN_ID                 equ 0           ; Channel ID
CHAN_OWNER              equ 4           ; Owner PID
CHAN_FLAGS              equ 8           ; Flags
CHAN_QUEUE_HEAD         equ 16          ; Queue head pointer
CHAN_QUEUE_TAIL         equ 24          ; Queue tail pointer
CHAN_QUEUE_COUNT        equ 32          ; Messages in queue
CHAN_WAITING_TASK       equ 40          ; Task waiting for message
CHAN_SIZE               equ 48

; Queue entry
QENTRY_NEXT             equ 0           ; Next entry
QENTRY_MSG              equ 8           ; Message pointer
QENTRY_SIZE             equ 16

; ==============================================================================
; IPC Initialization
; ==============================================================================
section .text

ipc_init:
    push rax
    push rcx
    push rdi

    ; Clear channel table
    mov rdi, channel_table
    mov rcx, MAX_CHANNELS * 8
    xor al, al
    rep stosb

    ; Initialize channel count
    mov dword [channel_count], 0
    mov dword [next_channel_id], 1

    pop rdi
    pop rcx
    pop rax
    ret

; ==============================================================================
; Create IPC Channel
; RDI = flags
; Returns: RAX = channel ID, or -1 on error
; ==============================================================================
ipc_create_channel:
    push rbx
    push rcx
    push rdx

    ; Check if we have room for more channels
    cmp dword [channel_count], MAX_CHANNELS
    jge .no_room

    ; Allocate channel structure
    push rdi
    mov rdi, CHAN_SIZE
    call kmalloc
    pop rdi
    test rax, rax
    jz .alloc_fail
    mov rbx, rax

    ; Initialize channel
    mov eax, [next_channel_id]
    mov [rbx + CHAN_ID], eax
    inc dword [next_channel_id]

    call get_current_pid
    mov [rbx + CHAN_OWNER], eax

    mov [rbx + CHAN_FLAGS], rdi
    mov qword [rbx + CHAN_QUEUE_HEAD], 0
    mov qword [rbx + CHAN_QUEUE_TAIL], 0
    mov dword [rbx + CHAN_QUEUE_COUNT], 0
    mov qword [rbx + CHAN_WAITING_TASK], 0

    ; Find free slot in channel table
    mov rcx, 0
.find_slot:
    cmp rcx, MAX_CHANNELS
    jge .table_full

    mov rax, [channel_table + rcx * 8]
    test rax, rax
    jz .found_slot

    inc rcx
    jmp .find_slot

.found_slot:
    mov [channel_table + rcx * 8], rbx
    inc dword [channel_count]

    ; Return channel ID
    mov eax, [rbx + CHAN_ID]
    jmp .done

.no_room:
.table_full:
.alloc_fail:
    mov rax, -1

.done:
    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Destroy IPC Channel
; RDI = channel ID
; Returns: RAX = 0 on success, -1 on error
; ==============================================================================
ipc_destroy_channel:
    push rbx
    push rcx

    ; Find channel
    call find_channel
    test rax, rax
    jz .not_found
    mov rbx, rax

    ; Verify ownership
    call get_current_pid
    cmp eax, [rbx + CHAN_OWNER]
    jne .not_owner

    ; Free all queued messages
    mov rax, [rbx + CHAN_QUEUE_HEAD]
.free_loop:
    test rax, rax
    jz .free_done

    mov rcx, [rax + QENTRY_NEXT]
    push rcx

    ; Free message
    mov rdi, [rax + QENTRY_MSG]
    call kfree

    ; Free queue entry
    mov rdi, rax
    call kfree

    pop rax
    jmp .free_loop

.free_done:
    ; Remove from table
    mov rcx, 0
.find_in_table:
    cmp rcx, MAX_CHANNELS
    jge .removed

    cmp [channel_table + rcx * 8], rbx
    jne .next_slot

    mov qword [channel_table + rcx * 8], 0
    dec dword [channel_count]
    jmp .removed

.next_slot:
    inc rcx
    jmp .find_in_table

.removed:
    ; Free channel structure
    mov rdi, rbx
    call kfree

    xor rax, rax
    jmp .done

.not_found:
.not_owner:
    mov rax, -1

.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Send IPC Message
; RDI = destination (channel ID)
; RSI = message buffer
; RDX = message size
; Returns: RAX = 0 on success, negative on error
; ==============================================================================
ipc_send:
    push rbx
    push rcx
    push r12
    push r13
    push r14

    mov r12, rdi                    ; Destination
    mov r13, rsi                    ; Buffer
    mov r14, rdx                    ; Size

    ; Validate size
    cmp r14, MAX_MESSAGE_SIZE
    ja .too_large

    ; Find destination channel
    mov rdi, r12
    call find_channel
    test rax, rax
    jz .no_channel
    mov rbx, rax

    ; Check queue full
    cmp dword [rbx + CHAN_QUEUE_COUNT], MAX_QUEUE_SIZE
    jge .queue_full

    ; Allocate message buffer
    mov rdi, r14
    add rdi, MSG_DATA               ; Include header
    call kmalloc
    test rax, rax
    jz .alloc_fail
    mov rcx, rax

    ; Fill message header
    push rcx
    call get_current_pid
    pop rcx
    mov [rcx + MSG_SENDER], eax
    mov [rcx + MSG_SIZE], r14d

    ; Copy message data
    push rcx
    lea rdi, [rcx + MSG_DATA]
    mov rsi, r13
    mov rcx, r14
    rep movsb
    pop rcx

    ; Allocate queue entry
    push rcx
    mov rdi, QENTRY_SIZE
    call kmalloc
    pop rcx
    test rax, rax
    jz .alloc_fail2
    
    mov qword [rax + QENTRY_NEXT], 0
    mov [rax + QENTRY_MSG], rcx

    ; Add to queue
    cli
    mov rdx, [rbx + CHAN_QUEUE_TAIL]
    test rdx, rdx
    jz .first_message

    mov [rdx + QENTRY_NEXT], rax
    mov [rbx + CHAN_QUEUE_TAIL], rax
    jmp .added

.first_message:
    mov [rbx + CHAN_QUEUE_HEAD], rax
    mov [rbx + CHAN_QUEUE_TAIL], rax

.added:
    inc dword [rbx + CHAN_QUEUE_COUNT]

    ; Wake waiting task if any
    mov rdi, [rbx + CHAN_WAITING_TASK]
    test rdi, rdi
    jz .no_waiter
    mov qword [rbx + CHAN_WAITING_TASK], 0
    call task_wake

.no_waiter:
    sti

    xor rax, rax                    ; Success
    jmp .done

.too_large:
    mov rax, -7                     ; E2BIG
    jmp .done

.no_channel:
    mov rax, -3                     ; ESRCH
    jmp .done

.queue_full:
    mov rax, -11                    ; EAGAIN
    jmp .done

.alloc_fail2:
    ; Free message buffer
    mov rdi, rcx
    call kfree
.alloc_fail:
    mov rax, -12                    ; ENOMEM

.done:
    pop r14
    pop r13
    pop r12
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Receive IPC Message
; RDI = channel ID
; RSI = buffer
; RDX = max size
; RCX = flags (0 = block, 1 = non-blocking)
; Returns: RAX = message size, or negative on error
; ==============================================================================
ipc_recv:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                    ; Channel
    mov r13, rsi                    ; Buffer
    mov r14, rdx                    ; Max size
    mov r15, rcx                    ; Flags

    ; Find channel
    mov rdi, r12
    call find_channel
    test rax, rax
    jz .no_channel
    mov rbx, rax

    ; Verify ownership
    call get_current_pid
    cmp eax, [rbx + CHAN_OWNER]
    jne .not_owner

.try_recv:
    cli

    ; Check if message available
    cmp dword [rbx + CHAN_QUEUE_COUNT], 0
    jne .have_message

    ; No message - block or return
    test r15, r15                   ; Non-blocking?
    jnz .would_block

    ; Block: save task and sleep
    call get_current_task
    mov [rbx + CHAN_WAITING_TASK], rax
    sti

    mov rdi, 0xFFFFFFFF             ; Sleep until woken
    call task_sleep
    jmp .try_recv

.have_message:
    ; Get message from queue
    mov rax, [rbx + CHAN_QUEUE_HEAD]
    mov rcx, [rax + QENTRY_NEXT]
    mov [rbx + CHAN_QUEUE_HEAD], rcx
    test rcx, rcx
    jnz .not_last
    mov qword [rbx + CHAN_QUEUE_TAIL], 0
.not_last:
    dec dword [rbx + CHAN_QUEUE_COUNT]
    sti

    ; Get message pointer
    mov rcx, [rax + QENTRY_MSG]

    ; Free queue entry
    push rcx
    mov rdi, rax
    call kfree
    pop rcx

    ; Copy message to user buffer
    mov eax, [rcx + MSG_SIZE]
    cmp rax, r14
    jle .size_ok
    mov rax, r14                    ; Truncate
.size_ok:
    push rax                        ; Save size to return

    mov rdi, r13
    lea rsi, [rcx + MSG_DATA]
    mov rdx, rax
    push rcx
.copy:
    test rdx, rdx
    jz .copy_done
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    dec rdx
    jmp .copy
.copy_done:
    pop rcx

    ; Free message
    mov rdi, rcx
    call kfree

    pop rax                         ; Return size
    jmp .done

.would_block:
    sti
    mov rax, -11                    ; EAGAIN
    jmp .done

.no_channel:
    mov rax, -3                     ; ESRCH
    jmp .done

.not_owner:
    mov rax, -1                     ; EPERM

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ==============================================================================
; Find Channel by ID
; RDI = channel ID
; Returns: RAX = channel pointer, or 0 if not found
; ==============================================================================
find_channel:
    push rcx
    push rdx

    mov rcx, 0
.loop:
    cmp rcx, MAX_CHANNELS
    jge .not_found

    mov rax, [channel_table + rcx * 8]
    test rax, rax
    jz .next

    cmp [rax + CHAN_ID], edi
    je .found

.next:
    inc rcx
    jmp .loop

.not_found:
    xor rax, rax

.found:
    pop rdx
    pop rcx
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

channel_count:      dd 0
next_channel_id:    dd 1

; ==============================================================================
; BSS Section
; ==============================================================================
section .bss

; Channel table
align 8
channel_table:
    resq MAX_CHANNELS
