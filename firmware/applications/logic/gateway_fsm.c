#include "gateway_fsm.h"

#define FSM_THREAD_STACK    2048
#define FSM_THREAD_PRIORITY 11
#define FSM_THREAD_TICK     5

static volatile fsm_state_t g_state = FSM_IDLE;
static          fsm_state_t g_prve_state  = FSM_STATE_MAX;
static struct rt_event g_fsm_event ;
static rt_uint32_t r_quiet = 0;

static rt_bool_t g_nmt_was_op = RT_FALSE ;
static rt_uint8_t g_rec_count = 0;
static rt_uint32_t t_rec ;

#define RECOVER_MAX   3u 
#define LINK_ERR_MASK (CO_CAN_ERRTX_BUS_OFF | CO_CAN_ERRTX_OVERFLOW )

/********************************************************************************* */
static rt_uint16_t fsm_can_err (void )
{
    CANopenNodeRTT *app =canopen_app_rtt_default();
    if(app == RT_NULL || app->canOpenStack == RT_NULL )
    {
        return 0xFFFF;
    }
    return app->canOpenStack->CANmodule->CANerrorStatus ;
}

/********************************************************************************* */
static rt_bool_t fsm_nmt_is_op (void )
{
    CANopenNodeRTT *app =canopen_app_rtt_default();
    if(app == RT_NULL || app->canOpenStack == RT_NULL ) 
    {
        return RT_FALSE;
    }
    return CO_NMT_getInternalState(app->canOpenStack->NMT) == CO_NMT_OPERATIONAL;
}

/********************************************************************************* */

static rt_bool_t fsm_link_ok (void )
{

    rt_bool_t link_ok = (fsm_can_err() == 0) && fsm_nmt_is_op() ;
    return link_ok;
}

/********************************************************************************* */

static rt_bool_t fsm_link_fault (void)
{
    uint16_t err = fsm_can_err();
    if(err != 0)
    {
        return RT_TRUE ;
    }
    if(g_nmt_was_op && !fsm_nmt_is_op ())
    {
        return RT_TRUE ;
    }
    return RT_FALSE ;
}

/********************************************************************************* */
static const char *gateway_fsm_to_name(fsm_state_t s)
{
    switch(s)
    {
        case FSM_IDLE :             return "IDLE" ;
        case FSM_COLLECTING :       return "COLLECTING" ;
        case FSM_FAULT :            return "FAULT" ;
        case FSM_RECOVERING :       return "RECOVERING" ;
        default :                   return "UNKNOWN";
    }
}

/********************************************************************************* */
static void fsm_rpdo_rx_cb(void *object)
{
    (void) object;
    gateway_fsm_post (FSM_EV_FRAME_IN);
}

/********************************************************************************* */
static rt_bool_t g_hooked = RT_FALSE ;

static void fsm_canopen_hook (void )
{
    CANopenNodeRTT *app =canopen_app_rtt_default();

    if(g_hooked || app == RT_NULL || app->canOpenStack == RT_NULL)
    {
        return ;
    }
    CO_RPDO_initCallbackPre(app->canOpenStack->RPDO, RT_NULL ,fsm_rpdo_rx_cb);
    g_hooked =RT_TRUE ;
    rt_kprintf("[fsm] RPDO rx hook installed !\n");
}

/********************************************************************************* */
fsm_state_t gateway_fsm_state (void)
{
    return g_state;
}

/********************************************************************************* */
const char *gateway_fsm_state_name (void )
{
    return gateway_fsm_to_name(g_state );
}

/********************************************************************************* */
 void gateway_fsm_process (void)
{
    fsm_canopen_hook();
    if(fsm_nmt_is_op() )   g_nmt_was_op = RT_TRUE ;
    fsm_state_t cur;
    rt_uint32_t evt = 0;
    rt_err_t ret ;
    ret = rt_event_recv (&g_fsm_event , 0xFFFFFFFF ,RT_EVENT_FLAG_OR | RT_EVENT_FLAG_CLEAR ,RT_WAITING_NO,&evt);
    if(g_nmt_was_op)
    {
        switch (g_state )
        {
            case FSM_IDLE :  
                if(evt & (1u << FSM_EV_FRAME_IN))
                {
                    g_state  = FSM_COLLECTING ;
                    r_quiet =rt_tick_get ();
                }      
                 break;

            case FSM_COLLECTING :    OD_RAM.x2100_status_value = OD_RAM.x2200_control_value;
                if(evt & (1u <<FSM_EV_FRAME_IN))
                {
                    r_quiet = rt_tick_get ();
                }
                break;
            case FSM_FAULT : if(evt & (1u << FSM_EV_CMD_RESET)) 
                        if(g_rec_count <RECOVER_MAX  )
                        {
                            g_rec_count++;
                            t_rec = rt_tick_get () ;
                            g_state = FSM_RECOVERING ;
                        }else {
                            rt_kprintf("[fsm] recover lack (%u / %u),power-cycle needed !\n",g_rec_count , RECOVER_MAX);
                        }
                       break;
            case FSM_RECOVERING : if(fsm_link_ok() && rt_tick_get ()- t_rec > 2000 )  {g_rec_count =0;   g_state = FSM_IDLE ;      }
                                    else if(!fsm_link_ok ()&& rt_tick_get() -t_rec > 5000)  {g_state = FSM_FAULT ;}
                        break;
            default :                   g_state = FSM_IDLE; 
                                    break;
        }
    }
        cur = g_state ;
    if(cur!= g_prve_state )
    {
        rt_kprintf("gateway_fsm_state from %s to %s \n",
            (g_prve_state == FSM_STATE_MAX )? "INIT" : gateway_fsm_to_name (g_prve_state),
            gateway_fsm_to_name (cur));
        g_prve_state = cur ;
    }
    
    rt_uint32_t now = rt_tick_get();

    if(fsm_nmt_is_op() )   g_nmt_was_op = RT_TRUE ;

    if(g_state != FSM_RECOVERING &&fsm_link_fault())  g_state = FSM_FAULT ;

    
    if (g_state == FSM_COLLECTING && now - r_quiet > 4000)
    {
        g_state = FSM_IDLE ;
    }
    

} 

/********************************************************************************* */
void gateway_fsm_post (fsm_event_t ev)
{
    rt_event_send(&g_fsm_event, 1u << ev);
}

/********************************************************************************* */
static int fsm_evt_init(void )
{
    rt_err_t ret = rt_event_init(&g_fsm_event ,"fsm_event",RT_IPC_FLAG_PRIO);
    if(ret != RT_EOK)
    {
        rt_kprintf("fsm event init failed :%d!\n", ret);
        return -1;
    }
    rt_kprintf("fsm event init success !\n");
    return 0;
}

/********************************************************************************* */
static void gateway_fsm_entry (void *parameter)
{
    (void ) parameter;

    while(1)
    {
        gateway_fsm_process ();
        rt_thread_mdelay(1);
    }
}

/********************************************************************************* */
int gateway_fsm_init (void)
{
    rt_thread_t tid = RT_NULL;

    tid = rt_thread_create ("gateway_fsm",gateway_fsm_entry ,RT_NULL,FSM_THREAD_STACK,FSM_THREAD_PRIORITY,FSM_THREAD_TICK);
    if(tid == RT_NULL)
    {
        rt_kprintf("[fsm] thread creat fsiled !\n");
        return -RT_ENOMEM;
    }

    fsm_evt_init();
    rt_thread_startup (tid);
    rt_kprintf("[fsm] thread start success!\n");

    return 0;
}
INIT_APP_EXPORT (gateway_fsm_init);

/********************************************************************************* */
static int fsm(int argc ,char **argv)
{
    (void ) argc;
    (void ) argv;

    rt_kprintf("state :%s (%d)\n", gateway_fsm_to_name(g_state),(int) g_state);
    rt_kprintf("prve state : %s\n" , gateway_fsm_to_name (g_prve_state));
    rt_kprintf("now tick : %d \n" , rt_tick_get ());

    return 0;
}
MSH_CMD_EXPORT(fsm , show gateway fsm state );

/********************************************************************************* */
static int fsm_tick (int argc , char **argv )
{
    (void ) argc;
    (void ) argv;
    gateway_fsm_post (FSM_EV_FRAME_IN);

    return 0;
}
MSH_CMD_EXPORT (fsm_tick , trigger fsm tick event );

/********************************************************************************* */

static int fsm_reset (int argc ,char** argv )
{
    (void ) argc;
    (void ) argv;
    gateway_fsm_post (FSM_EV_CMD_RESET);

    return 0;
}
MSH_CMD_EXPORT (fsm_reset , trigger fsm reset event );