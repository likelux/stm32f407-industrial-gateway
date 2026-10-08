#include "can_stats.h"

static uint32_t s_tx = 0;
static uint32_t s_rx = 0;

void can_stats_reset(void)
{
    s_tx = 0;
    s_rx = 0;
}

void can_stats_on_tx(void)
{
    s_tx++;
}

void can_stats_on_rx(void)
{
    s_rx++;
}

uint32_t can_stats_get_tx(void)
{
    return s_tx;
}

uint32_t can_stats_get_rx(void)
{
    return s_rx;
}

int32_t can_stats_loss(void)
{
    /* tx - rx，用有符号；rx > tx 时返回负数，不会下溢 */
    return (int32_t)((int64_t)s_tx - (int64_t)s_rx);
}
