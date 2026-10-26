/* HG633 diagnostic DW UART1. Early mappings only; not a production driver. */
    .macro addruart rx,tmp
    mrc p15, 0, \rx, c1, c0, 0
    tst \rx, #1
    moveq \rx, #0x10000000
    movne \rx, #0xd0000000
    orr \rx, \rx, #0x00100000
    orr \rx, \rx, #0x0000f000
    .endm
    .macro senduart rd,rx
    str \rd, [\rx]
    .endm
    .macro waituart rd,rx
1001:
    ldr \rd, [\rx, #0x14]
    tst \rd, #0x20
    beq 1001b
    .endm
    .macro busyuart rd,rx
1001:
    ldr \rd, [\rx, #0x14]
    tst \rd, #0x40
    beq 1001b
    .endm
