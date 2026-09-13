/* 最小启动代码：仅为验证工具链链路，非量产固件 */
.syntax unified
.cpu cortex-m4
.fpu fpv4-sp-d16
.thumb

.global g_pfnVectors
.global Reset_Handler

.section .isr_vector, "a", %progbits
.type g_pfnVectors, %object
g_pfnVectors:
    .word  _estack
    .word  Reset_Handler
    .word  0            /* NMI */
    .word  0            /* HardFault */
.size g_pfnVectors, . - g_pfnVectors

.section .text.Reset_Handler, "ax", %progbits
.type Reset_Handler, %function
Reset_Handler:
    /* 清零 .bss */
    ldr r0, =_sbss
    ldr r1, =_ebss
    movs r2, #0
1:  cmp r0, r1
    itt lt
    strlt r2, [r0], #4
    blt 1b

    /* 调用 main（此处验证链路，正常应为 SystemInit -> main） */
    bl main
2:  b 2b
.size Reset_Handler, . - Reset_Handler
