#ifndef CAN_STATS_H
#define CAN_STATS_H

#include <stdint.h>

void     can_stats_reset(void);
void     can_stats_on_tx(void);
void     can_stats_on_rx(void);
uint32_t can_stats_get_tx(void);
uint32_t can_stats_get_rx(void);
int32_t  can_stats_loss(void);

#endif /* CAN_STATS_H */
