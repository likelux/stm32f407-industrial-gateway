#include "gateway_fsm.h"
#include <rtdevice.h>       /* rt_device_find / RT_CAN_CMD_GET_STATUS：只有本文件用 */
#include "w7_log.h"

#define FSM_THREAD_STACK    2048
#define FSM_THREAD_PRIORITY 11
#define FSM_THREAD_TICK     5

static volatile fsm_state_t g_state = FSM_IDLE;
static          fsm_state_t g_prve_state  = FSM_STATE_MAX;
static          fsm_link_t g_prve_link = FSM_LINK_WAIT;

static rt_uint32_t t_link_ok;
static rt_bool_t link_ok_seen;
static  volatile rt_bool_t s_pending_frame;

static struct rt_event g_fsm_event ;
static rt_uint32_t r_quiet = 0;

static rt_bool_t g_nmt_was_op = RT_FALSE ;
static rt_uint8_t g_rec_count = 0;
static rt_uint32_t t_rec ;

static volatile rt_uint32_t g_evt_post = 0;
static volatile rt_uint32_t g_evt_recv = 0;
static volatile rt_uint32_t g_evt_used = 0;
static volatile rt_uint32_t g_evt_drop = 0;
static volatile rt_uint32_t g_rcv_base = 0;

static volatile rt_uint32_t g_fsm_rounds = 0;
static rt_uint8_t s_last_rxerr = 0xFF ;

#define RECOVER_MAX   3u 
/* 只有"真的断了"才算故障：bus-off 与收发溢出。
 * warning / passive 是降级但仍能通信，不计入 FAULT。
 * 注意 RX_OVERFLOW（0x0800）必须在内 —— 网关以收为主，漏了它就漏了主要失效模式。 */
#define LINK_ERR_MASK (CO_CAN_ERRTX_BUS_OFF | CO_CAN_ERRTX_OVERFLOW | CO_CAN_ERRRX_OVERFLOW )

/********************************************************************************* */

static rt_uint32_t fsm_drv_rcv(void)
{
    struct rt_can_status st ;
    rt_device_t dev = rt_device_find ("can1");

    if(dev ==RT_NULL)
    {
        return 0;
    }
    if(rt_device_control(dev, RT_CAN_CMD_GET_STATUS ,&st) != RT_EOK)
    {
        return 0;
    }
    return st.rcvpkg;
 }

 static rt_uint32_t fsm_drv_delta(void )
 {
    rt_uint32_t now = fsm_drv_rcv();
    if(now < g_rcv_base)
    {
        g_rcv_base = now ;
    }
    return now - g_rcv_base ;
 }

/********************************************************************************* */
static rt_bool_t fsm_stack_ready (void)
{
    CANopenNodeRTT *app = canopen_app_rtt_default();
    if(app == RT_NULL || app->canOpenStack == RT_NULL )
    {
        return RT_FALSE ;
    }
    return RT_TRUE;
}

/********************************************************************************* */

/* 返回 CANerrorStatus 位图；0xFFFF = 哨兵"栈不在，读不到"。
 * 只取一次指针并校验同一个指针，避免"先判 ready 再取指针"撞上
 * 0x82（Reset Communication）重建栈的窗口。真正的并发保护见 W7-2。 */
static rt_uint16_t fsm_can_err (void)
{
    CANopenNodeRTT *app =canopen_app_rtt_default();

    if(app == RT_NULL || app->canOpenStack == RT_NULL )
    {
        return 0xFFFF;
    }
    return app->canOpenStack->CANmodule->CANerrorStatus;
}

static rt_bool_t fsm_nmt_is_op(void )
{
    CANopenNodeRTT *app = canopen_app_rtt_default ();
    if(app == RT_NULL || app->canOpenStack == RT_NULL )
    {
        return RT_FALSE ;
    }
    return CO_NMT_getInternalState(app->canOpenStack->NMT ) == CO_NMT_OPERATIONAL;
}

/********************************************************************************* */
static fsm_link_t fsm_link_judge (void)
{
    rt_uint16_t err = fsm_can_err();

    if(err == 0xFFFF)
    {
        return FSM_LINK_WAIT;            /* 栈不在：既不算正常也不算故障 */
    }
    if(err & LINK_ERR_MASK)
    {
        return FSM_LINK_FAULT ;
    }
    if(!fsm_nmt_is_op())
    {
        return g_nmt_was_op ? FSM_LINK_FAULT : FSM_LINK_WAIT ;
    }
    return FSM_LINK_OK ;
}
/********************************************************************************* */
static rt_bool_t fsm_link_ok (void)
{
    return (fsm_link_judge() == FSM_LINK_OK ) ? RT_TRUE : RT_FALSE ;
}
/********************************************************************************* */
static rt_bool_t fsm_link_fault (void )
{
    return (fsm_link_judge () == FSM_LINK_FAULT ) ? RT_TRUE : RT_FALSE ;
}
/********************************************************************************* */
static const char * fsm_link_to_name (fsm_link_t m)
{
    switch (m)
    {
        case FSM_LINK_OK :              return "OK";
        case FSM_LINK_FAULT :           return "FAULT";
        case FSM_LINK_WAIT :            return "WAIT";
        default :                       return "UNKNOWN";
    }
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

static void fsm_canopen_hook (void )
{
    CANopenNodeRTT *app =canopen_app_rtt_default();
    void (*old)(void* );

    if(app == RT_NULL || app->canOpenStack == RT_NULL)
    {
        return ;
    }
    old = app->canOpenStack->RPDO->pFunctSignalPre;
    CO_RPDO_initCallbackPre(app->canOpenStack->RPDO, RT_NULL ,fsm_rpdo_rx_cb);
    
    
    if(old != fsm_rpdo_rx_cb)
    {
        rt_kprintf("[fsm] RPDO rx hook installed !\n");
    }

    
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
    if(evt & (1u << FSM_EV_FRAME_IN))
    {
        g_evt_recv++;
    }

    CANopenNodeRTT * app = canopen_app_rtt_default ();
    if(app !=RT_NULL &&app->canOpenStack != RT_NULL )
    {
        rt_uint8_t e = app->canOpenStack->RPDO->receiveError ;
        if((e == 1 || e == 12 || e == 13 ) && e != s_last_rxerr )
        {
            log_put(LOG_LEVEL_WRN ," RX err = %u \n",(unsigned) e) ;
        }
        s_last_rxerr = e ;
    }

    if(g_nmt_was_op)
    {
        switch (g_state )
        {
            case FSM_IDLE :  OD_RAM.x2100_status_value = 0 ;
                if(evt & (1u << FSM_EV_FRAME_IN))
                {
                    g_state  = FSM_COLLECTING ;
                    g_evt_used++;
                    r_quiet =rt_tick_get ();
                    log_put(LOG_LEVEL_INF , "RX ok st = IDLE ");
                }      
                 break;

            case FSM_COLLECTING :    OD_RAM.x2100_status_value = OD_RAM.x2200_control_value;
                                    
                if(evt & (1u <<FSM_EV_FRAME_IN))
                {
                    g_evt_used++;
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
                        if(evt & (1u <<FSM_EV_FRAME_IN))
                        {
                            s_pending_frame = RT_TRUE ;
                            g_evt_drop++;
                            log_put(LOG_LEVEL_WRN , "RX drop st = FAULT ");

                        }
                       break;
            case FSM_RECOVERING : if(fsm_link_ok() && rt_tick_get ()- t_rec > 2000 )  {
                                    g_rec_count =0;
                                    if(s_pending_frame){g_state = FSM_COLLECTING ; r_quiet = rt_tick_get ();}
                                    else                 {g_state = FSM_IDLE ;  }
                                    }
                                    else if(!fsm_link_ok ()&& rt_tick_get() -t_rec > 5000)  {g_state = FSM_FAULT ;}

                                    if(evt & (1u <<FSM_EV_FRAME_IN))
                                    {
                                        s_pending_frame = RT_TRUE ;
                                        g_evt_drop++;
                                        log_put(LOG_LEVEL_WRN , "RX drop st = RECOVER ");

                                    }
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

    if(evt & (1u <<FSM_EV_FRAME_IN) && !g_nmt_was_op) g_evt_drop++;

    if(fsm_link_ok())
    {
        if(!link_ok_seen)
        {
            link_ok_seen = RT_TRUE ;
            t_link_ok = now ;
        }
    }
    else {
        link_ok_seen =RT_FALSE;
    }

    if(g_state != FSM_RECOVERING &&fsm_link_fault())  
    {
        g_state = FSM_FAULT ;
    }
    if(g_state == FSM_FAULT && link_ok_seen && now-t_link_ok >3000)
    {
        g_rec_count =0;
        if(s_pending_frame ) {g_state = FSM_COLLECTING ;r_quiet = now ;}
        else                 {g_state = FSM_IDLE ;}
        rt_kprintf("[fsm] auto recover -> %s!\n" , gateway_fsm_to_name (g_state ));

    }
    
    if (g_state == FSM_COLLECTING && now - r_quiet > 4000)
    {
        g_state = FSM_IDLE ;
    }
    fsm_link_t g_link = fsm_link_judge ();
    if(g_link !=g_prve_link )
    {
       rt_kprintf ("FSM_LINK_T from %s to %s !\n",fsm_link_to_name (g_prve_link),fsm_link_to_name (g_link)); 
       g_prve_link = g_link ;
    }
    if(g_state != FSM_FAULT && g_state != FSM_RECOVERING )
    {
        s_pending_frame = RT_FALSE;
    }

} 

/********************************************************************************* */
void gateway_fsm_post (fsm_event_t ev)
{
    if(ev == FSM_EV_FRAME_IN)
    {
        g_evt_post++; 
    }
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
        g_fsm_rounds++;
        gateway_fsm_process ();
        static rt_uint32_t sum = 0, cnt = 0, last = 0;

        
rt_uint32_t now = rt_tick_get();
			if (last == 0) last = now;
sum += now - last;
last = now;
if (++cnt >= 100)
{
    sum = 0; cnt = 0;
}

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

    fsm_link_t link = fsm_link_judge ();
    rt_kprintf("state :%s (%d)\n", gateway_fsm_to_name(g_state),(int) g_state);
    rt_kprintf("prve state : %s\n" , gateway_fsm_to_name (g_prve_state));
    rt_kprintf("now tick : %d \n" , rt_tick_get ());

    rt_kprintf("link : %s  , stack_ready : %d  , can_err : 0x%04X  , nmt_op : %d\n",
               fsm_link_to_name (link ),
               (int )fsm_stack_ready (),
               (unsigned int )fsm_can_err (),
               (int )fsm_nmt_is_op ());

        rt_kprintf("[fsm] evt: drv=%u post=%u recv=%u used=%u drop=%u\n",
               (unsigned int)fsm_drv_delta(),
               (unsigned int)g_evt_post,
               (unsigned int)g_evt_recv,
               (unsigned int)g_evt_used,
               (unsigned int)g_evt_drop);
    rt_kprintf("od : x2200 = 0x%08x  x2100 = 0x %08x \n", (unsigned int)OD_RAM.x2200_control_value ,(unsigned int)OD_RAM.x2100_status_value);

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

static int fsm_clr (int argc ,char **argv )
{
    (void ) argc;
    (void ) argv;

    g_rcv_base = fsm_drv_rcv ();      /* 门① 只能用基线对齐 */
    g_evt_post = 0;
    g_evt_recv = 0;
    g_evt_used = 0;
    g_evt_drop = 0;

    rt_kprintf("[fsm] counters cleared\n");
    return 0;
}
MSH_CMD_EXPORT (fsm_clr , clear fsm observability counters );

static int fsm_rate(int argc ,char** argv )
{
    (void ) argc ;
    (void ) argv ;

    rt_kprintf("rounds = %u ,tick = %u \n",
                (unsigned int) g_fsm_rounds,
            (unsigned int ) rt_tick_get());
    return 0;
}
MSH_CMD_EXPORT (fsm_rate ,show fsm rounds and tick);
static int fsm_bench(int argc, char **argv)
{
    rt_uint32_t r0, t0, r1, t1;
    int i;
    (void)argc; (void)argv;

    r0 = g_fsm_rounds; t0 = rt_tick_get();
    rt_thread_mdelay(2000);
    r1 = g_fsm_rounds; t1 = rt_tick_get();

    for (i = 0; i < 3; i++)   /* 打 3 次，防止被日志劈掉看不见 */
    {
        rt_kprintf("\r\n[BENCH] rounds=%u tick=%u per=%uus\r\n",
                   (unsigned)(r1 - r0), (unsigned)(t1 - t0),
                   (unsigned)(((t1 - t0) * 1000u) / ((r1 - r0) + 1u)));
        rt_thread_mdelay(100);
    }
    return 0;
}
MSH_CMD_EXPORT(fsm_bench, measure fsm loop rate);