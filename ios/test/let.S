// let.S: a machine of its own for the engine, in place of Linux. Is an interrupt that waits taken at once when DAIF lets it through,
// also where the same instruction has before put back a DAIF that lets nothing through? Says how many of 2000 were missed.
// clang -target aarch64-none-elf -nostdlib -Wl,-Ttext=0x40200000 let.S; llvm-objcopy -O binary
    .arch armv8-a
    .text
    .globl _start
_start:
    b 1f
    .space 60                       // where Linux has its header
1:  adrp x1, vectors
    add x1, x1, :lo12:vectors
    msr vbar_el1, x1
    mov x0, #0x08000000             // GICD_CTLR: group 1, affinity routing
    mov w1, #0x12
    str w1, [x0]
    mov x0, #0x080a0000
    str wzr, [x0, #0x14]            // GICR_WAKER
    mov x0, #0x080b0000
    mov w1, #-1
    str w1, [x0, #0x80]             // group 1, all of them
    mov w1, #2
    str w1, [x0, #0x100]            // SGI 1 on
    mov x1, #7
    msr S3_0_C12_C12_5, x1          // ICC_SRE_EL1
    isb
    mov x1, #0xff
    msr S3_0_C4_C6_0, x1            // ICC_PMR_EL1
    mov x1, #1
    msr S3_0_C12_C12_7, x1          // ICC_IGRPEN1_EL1
    isb
    mov x20, #0                     // taken
    mov x23, #0                     // missed by MSR DAIF
    mov x24, #0                     // missed by MSR DAIFClr
    mov x25, #2000
loop:
    msr daifset, #15
    bl send
    mov x26, #4
2:  mov x0, #0x3c0                  // nested: nothing is let through yet
    bl restore
    subs x26, x26, #1
    b.ne 2b
    mov x22, x20
    mov x0, #0
    bl restore
    msr daifset, #15
    cmp x20, x22
    b.ne 3f
    add x23, x23, #1
    bl drop
3:  bl send
    mov x26, #4
4:  bl clear_a                      // only A and D
    subs x26, x26, #1
    b.ne 4b
    mov x22, x20
    msr daifclr, #3
    nop
    msr daifset, #15
    cmp x20, x22
    b.ne 5f
    add x24, x24, #1
    bl drop
5:  subs x25, x25, #1
    b.ne loop
    adr x1, t1
    bl text
    mov x0, x20
    bl number
    adr x1, t2
    bl text
    mov x0, x23
    bl number
    adr x1, t3
    bl text
    mov x0, x24
    bl number
    adr x1, t4
    bl text
    movz x0, #0x8400, lsl #16       // PSCI: off
    movk x0, #8
    hvc #0
6:  b 6b
restore:
    msr daif, x0
    ret
clear_a:
    msr daifclr, #12
    ret
send:                               // SGI 1 to this processor
    movz x0, #0x100, lsl #16
    orr x0, x0, #1
    msr S3_0_C12_C11_5, x0
    isb
    ret
drop:                               // the missed one, by hand
    mrs x0, S3_0_C12_C12_0
    msr S3_0_C12_C12_1, x0
    isb
    ret
text:
    mov x2, #0x09000000
7:  ldrb w0, [x1], #1
    cbz w0, 8f
    str w0, [x2]
    b 7b
8:  ret
number:                             // four digits
    mov x2, #0x09000000
    mov x3, #1000
    mov x6, #10
9:  udiv x4, x0, x3
    msub x0, x4, x3, x0
    add x4, x4, #'0'
    str w4, [x2]
    udiv x3, x3, x6
    cbnz x3, 9b
    ret
t1: .asciz "let: taken "
t2: .asciz " of 4000, missed by MSR DAIF "
t3: .asciz ", by MSR DAIFClr "
t4: .asciz "\n"
    .balign 2048
vectors:
    .space 0x280
    mrs x9, S3_0_C12_C12_0          // an IRQ
    add x20, x20, #1
    msr S3_0_C12_C12_1, x9
    eret
    .balign 2048
