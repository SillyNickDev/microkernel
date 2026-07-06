; ==============================================================================
; MicroKernel - Memory Manager
; kernel/memory.asm
;
; Physical and virtual memory management
; - Physical page allocator (bitmap-based)
; - Virtual memory (paging)
; - Kernel heap allocator
; ==============================================================================

[BITS 64]

%include "include/macros.inc"

; ==============================================================================
; Global Exports
; ==============================================================================
global memory_init
global page_alloc
global page_free
global page_map
global page_unmap
global kmalloc
global kfree
global get_physical_address

; ==============================================================================
; Constants
; ==============================================================================
MAX_PHYSICAL_MEMORY     equ 0x100000000     ; 4GB max supported
BITMAP_SIZE             equ MAX_PHYSICAL_MEMORY / PAGE_SIZE / 8  ; Bits per page

; Memory types (from E820/UEFI)
MEMORY_USABLE           equ 1
MEMORY_RESERVED         equ 2
MEMORY_ACPI_RECLAIMABLE equ 3
MEMORY_ACPI_NVS         equ 4
MEMORY_BAD              equ 5

; ==============================================================================
; Memory Initialization
; RDI = memory map pointer
; RSI = entry count (for BIOS) or additional info
; ==============================================================================
section .text

memory_init:
    push rbx
    push rcx
    push rdx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                    ; Save memory map pointer
    mov r13, rsi                    ; Save entry count

    ; Initialize bitmap to all 1s (all pages used)
    mov rdi, page_bitmap
    mov rcx, BITMAP_SIZE
    mov al, 0xFF
    rep stosb

    ; Parse memory map and mark usable regions
    test r12, r12
    jz .no_mmap

    mov r14, r12                    ; Current entry
    xor r15, r15                    ; Entry index

.parse_loop:
    cmp r15, r13
    jge .parse_done

    ; E820 entry format:
    ; 0-7: Base address
    ; 8-15: Length
    ; 16-19: Type
    ; 20-23: Extended attributes (optional)

    mov rax, [r14]                  ; Base address
    mov rbx, [r14 + 8]              ; Length
    mov ecx, [r14 + 16]             ; Type

    ; Check if usable
    cmp ecx, MEMORY_USABLE
    jne .next_entry

    ; Mark pages as free
    call mark_region_free

.next_entry:
    add r14, 24                     ; Next entry (standard E820 size)
    inc r15
    jmp .parse_loop

.parse_done:
    ; Reserve kernel memory (first 2MB)
    xor rdi, rdi
    mov rsi, 0x200000
    call mark_region_used

    jmp .init_heap

.no_mmap:
    ; No memory map - assume 16MB usable starting at 1MB
    mov rdi, 0x100000
    mov rsi, 0x1000000              ; 16MB
    call mark_region_free

    ; Reserve first 1MB
    xor rdi, rdi
    mov rsi, 0x100000
    call mark_region_used

.init_heap:
    ; Initialize kernel heap
    mov qword [heap_start], KERNEL_HEAP_START
    mov qword [heap_end], KERNEL_HEAP_START
    mov qword [heap_max], KERNEL_HEAP_START + KERNEL_HEAP_SIZE

    ; Initialize free list
    mov qword [free_list], 0

    pop r15
    pop r14
    pop r13
    pop r12
    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Mark Memory Region as Free
; RDI = base address
; RSI = length
; ==============================================================================
mark_region_free:
    push rax
    push rbx
    push rcx
    push rdx

    ; Align base up to page boundary
    add rdi, PAGE_SIZE - 1
    and rdi, ~(PAGE_SIZE - 1)

    ; Align length down
    and rsi, ~(PAGE_SIZE - 1)

    ; Calculate number of pages
    mov rcx, rsi
    shr rcx, 12                     ; / PAGE_SIZE

    test rcx, rcx
    jz .done

.loop:
    ; Calculate bitmap index
    mov rax, rdi
    shr rax, 12                     ; Page number
    mov rbx, rax
    shr rbx, 3                      ; Byte index
    and rax, 7                      ; Bit index

    ; Clear bit (mark as free)
    mov dl, 1
    mov cl, al
    shl dl, cl
    not dl
    and [page_bitmap + rbx], dl

    add rdi, PAGE_SIZE
    mov rcx, rsi
    shr rcx, 12
    dec rcx
    mov rsi, rcx
    shl rsi, 12
    test rcx, rcx
    jnz .loop

.done:
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Mark Memory Region as Used
; RDI = base address
; RSI = length
; ==============================================================================
mark_region_used:
    push rax
    push rbx
    push rcx
    push rdx

    ; Align base down
    and rdi, ~(PAGE_SIZE - 1)

    ; Align length up
    add rsi, PAGE_SIZE - 1
    and rsi, ~(PAGE_SIZE - 1)

    ; Calculate number of pages
    mov rcx, rsi
    shr rcx, 12

    test rcx, rcx
    jz .done

.loop:
    ; Calculate bitmap index
    mov rax, rdi
    shr rax, 12
    mov rbx, rax
    shr rbx, 3
    and rax, 7

    ; Set bit (mark as used)
    mov dl, 1
    mov cl, al
    shl dl, cl
    or [page_bitmap + rbx], dl

    add rdi, PAGE_SIZE
    dec rcx
    jnz .loop

.done:
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Allocate Physical Page
; Returns: RAX = physical address, or 0 if out of memory
; ==============================================================================
page_alloc:
    push rbx
    push rcx
    push rdx

    ; Scan bitmap for free page
    xor rcx, rcx                    ; Byte index

.scan_loop:
    cmp rcx, BITMAP_SIZE
    jge .no_memory

    ; Check if any bit is clear in this byte
    mov al, [page_bitmap + rcx]
    cmp al, 0xFF
    je .next_byte

    ; Find first clear bit
    xor rbx, rbx                    ; Bit index
.find_bit:
    bt eax, ebx
    jnc .found
    inc rbx
    cmp rbx, 8
    jl .find_bit

.next_byte:
    inc rcx
    jmp .scan_loop

.found:
    ; Mark page as used
    bts dword [page_bitmap + rcx], ebx

    ; Calculate physical address
    mov rax, rcx
    shl rax, 3                      ; * 8 (bits per byte)
    add rax, rbx                    ; Add bit index
    shl rax, 12                     ; * PAGE_SIZE

    ; Zero the page
    push rdi
    push rcx
    mov rdi, rax
    mov rcx, PAGE_SIZE / 8
    push rax
    xor rax, rax
    rep stosq
    pop rax
    pop rcx
    pop rdi

    jmp .done

.no_memory:
    xor rax, rax

.done:
    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Free Physical Page
; RDI = physical address
; ==============================================================================
page_free:
    push rax
    push rbx
    push rcx

    ; Calculate bitmap index
    mov rax, rdi
    shr rax, 12                     ; Page number
    mov rbx, rax
    shr rbx, 3                      ; Byte index
    and rax, 7                      ; Bit index

    ; Clear bit
    btr dword [page_bitmap + rbx], eax

    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Map Virtual Page
; RDI = virtual address
; RSI = physical address
; RDX = flags (PTE_PRESENT, PTE_WRITABLE, etc.)
; Returns: RAX = 0 on success, -1 on failure
; ==============================================================================
page_map:
    push rbx
    push rcx
    push r8
    push r9
    push r10
    push r11

    mov r8, rdi                     ; Virtual address
    mov r9, rsi                     ; Physical address
    mov r10, rdx                    ; Flags

    ; Get PML4 entry
    mov rax, cr3
    and rax, ~0xFFF                 ; Clear flags

    mov rbx, r8
    shr rbx, 39
    and rbx, 0x1FF                  ; PML4 index

    mov rcx, [rax + rbx * 8]        ; PML4 entry
    test rcx, PTE_PRESENT
    jnz .have_pdpt

    ; Allocate PDPT
    call page_alloc
    test rax, rax
    jz .fail
    or rax, PTE_PRESENT | PTE_WRITABLE
    mov r11, rax
    mov rax, cr3
    and rax, ~0xFFF
    mov [rax + rbx * 8], r11
    mov rcx, r11

.have_pdpt:
    and rcx, ~0xFFF                 ; Get PDPT address

    mov rbx, r8
    shr rbx, 30
    and rbx, 0x1FF                  ; PDPT index

    mov rax, [rcx + rbx * 8]
    test rax, PTE_PRESENT
    jnz .have_pd

    ; Allocate PD
    push rcx
    push rbx
    call page_alloc
    pop rbx
    pop rcx
    test rax, rax
    jz .fail
    or rax, PTE_PRESENT | PTE_WRITABLE
    mov [rcx + rbx * 8], rax

.have_pd:
    mov rax, [rcx + rbx * 8]
    and rax, ~0xFFF                 ; Get PD address
    mov rcx, rax

    mov rbx, r8
    shr rbx, 21
    and rbx, 0x1FF                  ; PD index

    mov rax, [rcx + rbx * 8]
    test rax, PTE_PRESENT
    jnz .have_pt

    ; Allocate PT
    push rcx
    push rbx
    call page_alloc
    pop rbx
    pop rcx
    test rax, rax
    jz .fail
    or rax, PTE_PRESENT | PTE_WRITABLE
    mov [rcx + rbx * 8], rax

.have_pt:
    mov rax, [rcx + rbx * 8]
    and rax, ~0xFFF
    mov rcx, rax

    mov rbx, r8
    shr rbx, 12
    and rbx, 0x1FF                  ; PT index

    ; Set PT entry
    mov rax, r9                     ; Physical address
    and rax, ~0xFFF
    or rax, r10                     ; Add flags
    mov [rcx + rbx * 8], rax

    ; Invalidate TLB entry
    invlpg [r8]

    xor rax, rax                    ; Success
    jmp .done

.fail:
    mov rax, -1

.done:
    pop r11
    pop r10
    pop r9
    pop r8
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Unmap Virtual Page
; RDI = virtual address
; ==============================================================================
page_unmap:
    push rax
    push rbx
    push rcx

    ; Navigate page tables
    mov rax, cr3
    and rax, ~0xFFF

    mov rbx, rdi
    shr rbx, 39
    and rbx, 0x1FF
    mov rcx, [rax + rbx * 8]
    test rcx, PTE_PRESENT
    jz .done
    and rcx, ~0xFFF

    mov rbx, rdi
    shr rbx, 30
    and rbx, 0x1FF
    mov rax, [rcx + rbx * 8]
    test rax, PTE_PRESENT
    jz .done
    and rax, ~0xFFF
    mov rcx, rax

    mov rbx, rdi
    shr rbx, 21
    and rbx, 0x1FF
    mov rax, [rcx + rbx * 8]
    test rax, PTE_PRESENT
    jz .done
    and rax, ~0xFFF
    mov rcx, rax

    mov rbx, rdi
    shr rbx, 12
    and rbx, 0x1FF

    ; Clear PT entry
    mov qword [rcx + rbx * 8], 0

    ; Invalidate TLB
    invlpg [rdi]

.done:
    pop rcx
    pop rbx
    pop rax
    ret

; ==============================================================================
; Get Physical Address from Virtual
; RDI = virtual address
; Returns: RAX = physical address, or 0 if not mapped
; ==============================================================================
get_physical_address:
    push rbx
    push rcx

    mov rax, cr3
    and rax, ~0xFFF

    ; PML4
    mov rbx, rdi
    shr rbx, 39
    and rbx, 0x1FF
    mov rcx, [rax + rbx * 8]
    test rcx, PTE_PRESENT
    jz .not_mapped
    and rcx, ~0xFFF

    ; PDPT
    mov rbx, rdi
    shr rbx, 30
    and rbx, 0x1FF
    mov rax, [rcx + rbx * 8]
    test rax, PTE_PRESENT
    jz .not_mapped
    and rax, ~0xFFF
    mov rcx, rax

    ; PD
    mov rbx, rdi
    shr rbx, 21
    and rbx, 0x1FF
    mov rax, [rcx + rbx * 8]
    test rax, PTE_PRESENT
    jz .not_mapped
    test rax, PTE_HUGE
    jnz .huge_page
    and rax, ~0xFFF
    mov rcx, rax

    ; PT
    mov rbx, rdi
    shr rbx, 12
    and rbx, 0x1FF
    mov rax, [rcx + rbx * 8]
    test rax, PTE_PRESENT
    jz .not_mapped

    ; Get physical address
    and rax, ~0xFFF
    mov rbx, rdi
    and rbx, 0xFFF
    or rax, rbx
    jmp .done

.huge_page:
    ; 2MB page
    and rax, ~0x1FFFFF
    mov rbx, rdi
    and rbx, 0x1FFFFF
    or rax, rbx
    jmp .done

.not_mapped:
    xor rax, rax

.done:
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Kernel Malloc (Simple bump allocator with free list)
; RDI = size in bytes
; Returns: RAX = pointer, or 0 if out of memory
; ==============================================================================
kmalloc:
    push rbx
    push rcx
    push rdx

    ; Align size to 16 bytes + header
    add rdi, 8 + 15
    and rdi, ~15

    ; Check free list first
    mov rax, [free_list]
    test rax, rax
    jz .alloc_new

    ; Search free list for suitable block
    xor rbx, rbx                    ; Previous pointer
.search_free:
    test rax, rax
    jz .alloc_new

    mov rcx, [rax]                  ; Block size
    cmp rcx, rdi
    jge .found_free

    mov rbx, rax
    mov rax, [rax + 8]              ; Next pointer
    jmp .search_free

.found_free:
    ; Remove from free list
    mov rcx, [rax + 8]              ; Next pointer
    test rbx, rbx
    jz .update_head
    mov [rbx + 8], rcx
    jmp .return_block
.update_head:
    mov [free_list], rcx

.return_block:
    ; Return pointer after header
    add rax, 8
    jmp .done

.alloc_new:
    ; Bump allocator
    mov rax, [heap_end]
    mov rcx, rax
    add rcx, rdi

    ; Check heap limit
    cmp rcx, [heap_max]
    ja .out_of_memory

    ; Store size in header
    mov [rax], rdi
    mov [heap_end], rcx

    ; Return pointer after header
    add rax, 8
    jmp .done

.out_of_memory:
    xor rax, rax

.done:
    pop rdx
    pop rcx
    pop rbx
    ret

; ==============================================================================
; Kernel Free
; RDI = pointer to free
; ==============================================================================
kfree:
    push rax
    push rbx

    test rdi, rdi
    jz .done

    ; Get header (size is stored before pointer)
    sub rdi, 8

    ; Add to free list
    mov rax, [free_list]
    mov [rdi + 8], rax              ; Next = old head
    mov [free_list], rdi            ; Head = this block

.done:
    pop rbx
    pop rax
    ret

; ==============================================================================
; Data Section
; ==============================================================================
section .data

heap_start:     dq 0
heap_end:       dq 0
heap_max:       dq 0
free_list:      dq 0

; ==============================================================================
; BSS Section
; ==============================================================================
section .bss

; Physical page bitmap
align 4096
page_bitmap:
    resb BITMAP_SIZE
