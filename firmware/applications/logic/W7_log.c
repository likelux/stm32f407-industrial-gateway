#include "w7_log.h"
#include <string.h>

#define LOG_Q_SIZE 8
#define LOG_Q_MASK (LOG_Q_SIZE-1)
#define LOG_THREAD_PRIO 20
#define LOG_THREAD_STACK_SIZE 1024
#define LOG_THREAD_TICK 10

static struct log_msg log_buf [LOG_Q_SIZE] ;
static volatile rt_uint8_t log_widx ;
static volatile rt_uint8_t log_ridx ;
static volatile rt_uint32_t log_drop =0;
static struct rt_semaphore log_sem; 
static volatile rt_uint8_t log_number =0;
static struct rt_thread log_thread ;
/* 8 字节对齐：Keil(ARMCC) 用 __align，GCC 用 __attribute__ —— 两条工具链都要能编 */
#if defined(__CC_ARM) || defined(__ARMCC_VERSION)
__align(8)
#endif
static rt_uint8_t log_thread_stack [LOG_THREAD_STACK_SIZE]
#if !defined(__CC_ARM) && !defined(__ARMCC_VERSION)
    __attribute__((aligned(8)))
#endif
    ;


static const char* log_show_level_name(rt_uint8_t level )
{
    switch (level)
    {
        case LOG_LEVEL_INF : return "INF";
        case LOG_LEVEL_WRN : return "WRN";
        case LOG_LEVEL_ERR : return "ERR";
        default : return "???";
    }
} 


void log_put (rt_uint8_t level ,const char* fmt ,...)
{
  
    struct log_msg msg;
    char  tmp [LOG_TEXT_SIZE_MAX];
    rt_int32_t n;
    rt_base_t irq;

    va_list ap;

    msg.log_tick = rt_tick_get();
    msg.log_level = level ;
    msg.log_truncated =0;

    va_start (ap , fmt );
    n=rt_vsnprintf(tmp,sizeof(tmp),fmt ,ap);
    va_end (ap);

    if(n>=(rt_int32_t)sizeof(tmp))
    {
        msg.log_truncated=1;
        msg.log_length = (rt_uint8_t )(sizeof(tmp) -1);
    }
    else if(n<0){return;}
    else {
        msg.log_length = (rt_uint8_t)n;
    }



    irq = rt_hw_interrupt_disable ();

    if(log_number >=LOG_Q_SIZE)
    {
        log_drop++;
        rt_hw_interrupt_enable (irq);
        return ;
    }
    else {
        memcpy (&msg.text,&tmp,sizeof(tmp));
        memcpy (&log_buf[log_widx],&msg,sizeof(msg));
        log_widx = (log_widx+1) & LOG_Q_MASK;
        log_number++;
    }

    rt_hw_interrupt_enable (irq);
    rt_sem_release (&log_sem);

}

rt_bool_t log_get (struct log_msg * out )
{
    rt_base_t irq;
    irq = rt_hw_interrupt_disable ();

    if(log_number == 0)
    {
        rt_hw_interrupt_enable (irq );
        return RT_FALSE ;
    }
    else {
        memcpy(out ,&log_buf[log_ridx],sizeof(struct log_msg));
        log_ridx =(log_ridx + 1 ) & LOG_Q_MASK ;
        log_number-- ;
        rt_hw_interrupt_enable (irq );
        return RT_TRUE ;

    }

}

static void log_thread_entry(void *parameter)
{
    struct log_msg m;

    while (1)
    {
        if(rt_sem_take(&log_sem ,RT_WAITING_FOREVER ) == RT_EOK )
        {
            if(log_get(&m))
            {
                rt_kprintf("[%s%c] %u.%03uS %s\n",log_show_level_name(m.log_level),m.log_truncated? '!' : ' ',m.log_tick/1000,m.log_tick%1000,m.text);
            }
            else {
                rt_kprintf("log_get failed !\n");
            }
        }

    }

}

int log_init()
{
    rt_err_t err; 
    err = rt_sem_init(&log_sem,"log",0, RT_IPC_FLAG_FIFO);
    if(err != RT_EOK )
    {
        rt_kprintf("log_sem init failed %d!\n",err);
        return -RT_ERROR;
    }
    else {
        rt_kprintf("log_sem init success !\n");
    }

    err = rt_thread_init (&log_thread, "log_thread", log_thread_entry, RT_NULL ,log_thread_stack,LOG_THREAD_STACK_SIZE,LOG_THREAD_PRIO,LOG_THREAD_TICK);
    if(err == RT_EOK)
    {
        rt_thread_startup(&log_thread );
        rt_kprintf("log_thread init success !\n");
    } 
    else {
        rt_kprintf("log_thread init failed %d \n",err );
        return -RT_ERROR;
    }

    return RT_EOK; 
}
INIT_COMPONENT_EXPORT(log_init);

static int log_drop_see(int argc,char** argv)
{
    rt_kprintf("log_drop = %d\n",log_drop);
    return 0;
}
MSH_CMD_EXPORT (log_drop_see ,show dropped);

