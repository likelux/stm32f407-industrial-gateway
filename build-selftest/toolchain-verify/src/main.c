/* 最小主程序：仅为验证工具链链路 */
#include <stdint.h>

volatile uint32_t g_boot_count;

static void delay(volatile uint32_t n)
{
    while (n-- > 0) { __asm__ volatile ("nop"); }
}

int main(void)
{
    g_boot_count = 1;

    for (;;) {
        delay(1000000);
        g_boot_count++;
    }
}
