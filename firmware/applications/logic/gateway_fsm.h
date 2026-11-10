#ifndef __GATEWAY_FSM_H__
#define __GATEWAY_FSM_H__

#include <rtthread.h>
#include <CO_app_RTT.h>
#include <CO_PDO.h>
#include <OD.h>

/*链路状态*/
typedef enum {
    FSM_LINK_WAIT ,
    FSM_LINK_OK,
    FSM_LINK_FAULT
}fsm_link_t ;
/*状态机状态*/
typedef enum{
    FSM_IDLE =0 ,
    FSM_COLLECTING ,
    FSM_FAULT ,
    FSM_RECOVERING,
    FSM_STATE_MAX
} fsm_state_t ;

/*状态机事件*/
typedef enum {
    FSM_EV_NOME =0,
    FSM_EV_FRAME_IN,
    FSM_EV_CMD_RESET ,
    FSM_EV_TICK_1MS ,
    FSM_EV_LINK_BAD 
} fsm_event_t ;

int gateway_fsm_init (void );
void gateway_fsm_process (void );
void gateway_fsm_post (fsm_event_t ev );
fsm_state_t gateway_fsm_state (void ); 
const char *gateway_fsm_state_name (void );
#endif
