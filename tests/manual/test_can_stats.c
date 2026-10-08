#include <stdio.h>
#include "can_stats.h"

static int g_fail = 0;

static void check_int(const char *name, int32_t got, int32_t want)
{
    if (got == want) {
        printf("  PASS  %-20s got=%d want=%d\n", name, got, want);
    } else {
        printf("  FAIL  %-20s got=%d want=%d\n", name, got, want);
        g_fail = 1;
    }
}

int main(void)
{
    /* 用例1：正常 tx=10 rx=9 → loss=1 */
    can_stats_reset();
    for (int i = 0; i < 10; i++) can_stats_on_tx();
    for (int i = 0; i < 9;  i++) can_stats_on_rx();
    printf("[case1 normal]\n");
    check_int("tx",   (int32_t)can_stats_get_tx(),   10);
    check_int("rx",   (int32_t)can_stats_get_rx(),    9);
    check_int("loss", can_stats_loss(),               1);

    /* 用例2：边界 0/0 → loss=0 */
    can_stats_reset();
    printf("[case2 zero]\n");
    check_int("tx",   (int32_t)can_stats_get_tx(),    0);
    check_int("rx",   (int32_t)can_stats_get_rx(),    0);
    check_int("loss", can_stats_loss(),               0);

    /* 用例3：异常 tx=5 rx=8 → loss=-3（负数，证明没下溢） */
    can_stats_reset();
    for (int i = 0; i < 5; i++) can_stats_on_tx();
    for (int i = 0; i < 8; i++) can_stats_on_rx();
    printf("[case3 overflow-guard]\n");
    check_int("tx",   (int32_t)can_stats_get_tx(),    5);
    check_int("rx",   (int32_t)can_stats_get_rx(),    8);
    check_int("loss", can_stats_loss(),              -3);   /* 等下改错这里 */

    if (g_fail) {
        printf("\nRESULT: FAIL\n");
        return 1;
    }
    printf("\nRESULT: ALL PASS\n");
    return 0;
}