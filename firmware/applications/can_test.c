#include <rtthread.h>
#include <rtdevice.h>
#include <board.h>
#include <drv_gpio.h>
#include  <stm32f4xx_hal.h>
#include <stdlib.h>
#include "can_stats.h"

#define CAN_DEV_NAME "can1"

static rt_device_t can_dev;

static rt_sem_t can_rx_sem = RT_NULL ; //信号量
static struct rt_thread can_rx_tid ; //控制块

static rt_uint8_t can_rx_stack [1024] ; //线程栈

volatile rt_uint32_t g_rx_frame  = 0 ; //线程读出帧数
volatile rt_uint32_t g_rx_wakeup = 0 ; //线程唤醒次数




/*can中断回调——在中断上下文被调用*/
static rt_err_t can_rx_call (rt_device_t dev , rt_size_t size )
{
    if(can_rx_sem )
    {
        rt_sem_release(can_rx_sem);
    }
    return RT_EOK;
}
/*can帧处理函数 */
static void can_frame_process(struct rt_can_msg msg, rt_size_t n)
{
    if(n > 0)
        {
            can_stats_on_rx();

            if(can_stats_get_rx() <= 3)
            {
                rt_kprintf("RX id :%x  IDE : %d LEN: %d data: %02x %02x %02x %02x %02x %02x %02x %02x \n",
                msg.id,msg.ide ,msg.len,
                msg.data[0],msg.data[1],msg.data[2],msg.data[3],
                msg.data[4],msg.data[5],msg.data[6],msg.data[7]);
            }
            else if(can_stats_get_rx() % 1000 ==0 && can_stats_get_rx() != 0)
            {
                int32_t loss = can_stats_loss();
                rt_kprintf("RX total : %d loss : %d\n",can_stats_get_rx(),loss);    
            }
           
        }
}
/*线程： 等信号量，读FIFO，睡眠*/ 

static void can_rx_thread_entry (void *param)
{
    struct rt_can_msg rx_msg ={0};
    while(1)
    {
        if(can_dev == RT_NULL)
        {
            rt_kprintf("can1 NOT fount 3\n");
            rt_thread_mdelay(100);
            continue ;
        }
        rt_sem_take (can_rx_sem , RT_WAITING_FOREVER); 
        g_rx_wakeup++;
        while(1)
        {
            rx_msg.hdr_index = -1 ;
            rt_size_t n = rt_device_read (can_dev , 0, &rx_msg , sizeof(rx_msg));

            if(n == 0 || rx_msg.hdr_index == -1)
            break ;
            g_rx_frame ++ ;
            can_frame_process (rx_msg,n); 
        }
        
    }
}

int can_send (void )
{
    if(can_dev == RT_NULL)
    {
        rt_kprintf("can1 NOT found2 !\n");
        return -RT_ERROR;
    }

    struct rt_can_msg msg = {0};
    rt_uint32_t n = 0;
    
    msg.id = 0x123;             //标准帧ID
    msg.len = 8;             //数据长度8字节
    msg.ide =RT_CAN_STDID;             //标准帧
    msg.rtr =RT_CAN_DTR ;             //数据帧

    for(int i=0;i<8;i++)
    {
        msg.data[i] = i;
    }

    n = rt_device_write(can_dev, 0, &msg, sizeof(msg)); 

    //rt_kprintf("write ret : %d\n",n);
    can_stats_on_tx();

    return  0;
}
MSH_CMD_EXPORT(can_send,send one can frame) ;

//调用can_send，
static int can_burst (int  argc , char **argv)
{
    if(argc <2 )
    {
        rt_kprintf("can_burat <count > ! \r\n");
        return -RT_ERROR;
    }

    int n = strtoul(argv[1],NULL ,10);
    for (int i =0; i<n;i++)
    {
        can_send ();
    }

    rt_kprintf ("can_burst done \r\n");
    return 0;
}
MSH_CMD_EXPORT(can_burst , send N can frames in a loop);

/*初始化 ： 创建信号量，注册回调 ，启动线程*/
int can_test_init(void )
{
    rt_err_t ret = RT_EOK ;

    /*配置can1时钟和引脚*/
    can_stats_reset();
    
    /*1.创建信号量，初始值为0，没有数据*/
    can_rx_sem = rt_sem_create("can_rx_sem" ,0 ,RT_IPC_FLAG_FIFO);
    if(can_rx_sem == RT_NULL)
    {
        rt_kprintf("creat can_rx_sem failed / \n");
        return -RT_ERROR;
    }
    /*2.找到并打开can设备*/
    can_dev =rt_device_find (CAN_DEV_NAME);
    if(can_dev == RT_NULL)
    {
        rt_kprintf("can1 NOT found !\n");
        return -RT_ERROR ;
    }
    /*3.打开设备，启用中断接收模式*/
    ret = rt_device_open (can_dev ,RT_DEVICE_FLAG_INT_RX | RT_DEVICE_FLAG_INT_TX );
    if(ret !=RT_EOK)
    {
        rt_kprintf("register can_rx_call failed !\n");
        return -RT_ERROR;
    }
    rt_kprintf("can1 open ok\n");
   /*4.注册回调函数,收帧后放信号量*/    
    rt_device_set_rx_indicate (can_dev ,can_rx_call) ;
    /*5.创建接收线程*/
    ret = rt_thread_init(&can_rx_tid
        ,"canrx"
        ,can_rx_thread_entry
        ,RT_NULL
        ,can_rx_stack
        ,sizeof(can_rx_stack)
        ,20
				,10
    );
    if(ret != RT_EOK)
    {
        rt_kprintf("creat can_rx_thread_entry failed !\n");
        return -RT_ERROR;
    }
    rt_thread_startup(&can_rx_tid);
    /* 回环模式：自己发的帧自己能收到 */
    rt_uint32_t mode = RT_CAN_MODE_NORMAL;
    ret = rt_device_control(can_dev, RT_CAN_CMD_SET_MODE, (void *)mode);
    /*                                                   ↑ 注意：传【值】不是【地址】 */
    rt_kprintf("set loopback: %d\n", ret);
    ret = rt_device_control(can_dev, RT_CAN_CMD_START, (void *)1);
    rt_kprintf("start can: %d\n", ret);
    
    rt_kprintf("can event driver init ok\n");
    return RT_EOK;
}
MSH_CMD_EXPORT(can_test_init,init can event driver) ;

static int canopen_status (int argc ,char **argv )
{
    static const char *thr_name [3] = {"co_main" ,"co_rx","co_rt"};
    rt_thread_t t;

    rt_device_t dev;

    int missing =0;
    dev = rt_device_find (CAN_DEV_NAME);
    if(dev == RT_NULL)
    {
        rt_kprintf("can1 NOT find !\n");
        return -RT_ERROR;
    }
    rt_kprintf("can1 :found !\n  dev->ref_count :%d \n",dev->ref_count );

    for (int i=0;i<3 ;i++)
    {
        t =rt_thread_find ((char *)thr_name[i]);
        
        if (t== RT_NULL)
        {
            rt_kprintf (" %s missing \n",thr_name [i]);
            missing++;
            continue ;
        }else {
            rt_kprintf(" %s found  ,stat :%d  , stack :%d \n",thr_name [i],(int )t->sched_thread_ctx.stat,t->stack_size);
        }
    }
    rt_kprintf("CANopenNode: %s\n", (missing == 0) ? "RUNNING" : "NOT RUNNING");
    return RT_EOK;
}
MSH_CMD_EXPORT(canopen_status ,canopen_status ok );

static int net_status (int argc , char **argv )
{
    static const char *thr_name [3] ={"tcpip","etx", "erx"};
    rt_device_t net_dev ;
    rt_thread_t t;

    int missing = 0,i;
    net_dev=rt_device_find ("e0");
    if(net_dev == RT_NULL)
    {
        rt_kprintf("e0 NOT found !\n ");
        return -RT_ERROR;
    }
    rt_kprintf("e0 found !\n");

   for(i=0 ;i<3;i++)
   {
    t = rt_thread_find ((char *) thr_name[i] );
    if(t== RT_NULL)
    {
        rt_kprintf("%s missing !\n" , thr_name [i]);
        missing ++;
        continue ;
    } 
    rt_kprintf ("%s found !\n",thr_name[i]);
   }
   rt_kprintf ("net %s \n" ,(missing == 0)? "RUNNING " : "NOT RUNNING");
   return RT_EOK ;
}
MSH_CMD_EXPORT (net_status , net_status ok);