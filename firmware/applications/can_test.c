#include <rtthread.h>
#include <rtdevice.h>
#include <board.h>
#include <drv_gpio.h>
#include  <stm32f4xx_hal.h>
#include <stdlib.h>

#define CAN_DEV_NAME "can1"

static rt_device_t can_dev;

static rt_uint32_t rx_cnt = 0;   //收到多少帧
static rt_uint32_t rx_err =0;   //接受错误次数
static rt_uint32_t tx_cnt =0 ;   //发送多少帧

/*手动添加CAN1的时钟和引脚，不依赖HAL_CAN_MspInit的钩子*/

static int can1_hw_prepare (void  )
{
    GPIO_InitTypeDef gpio={0};

    /*1.使能时钟*/ 
    __HAL_RCC_CAN1_CLK_ENABLE();
    __HAL_RCC_GPIOD_CLK_ENABLE ();

    /*2.配置PD0（RX）/PD1（TX）为CAN1为复用功能AF9*/

    gpio.Pin=GPIO_PIN_0 | GPIO_PIN_1;
    gpio.Mode=GPIO_MODE_AF_PP;
    gpio.Pull=GPIO_PULLUP;
    gpio.Speed=GPIO_SPEED_FREQ_HIGH;
    gpio.Alternate=GPIO_AF9_CAN1;
    HAL_GPIO_Init(GPIOD,&gpio);

    rt_kprintf("CAN1 gpio ready : PD0/PD1 as AF9\n");

    return RT_EOK;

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

    rt_kprintf("write ret : %d\n",n);
    tx_cnt++;

    return  0;
}
MSH_CMD_EXPORT(can_send,send one can frame) ;

//----------------CAN接收线程-------------------------------------


static void  can_rx_thread_entry (void *param)
{
    struct rt_can_msg msg= {0};
    rt_uint32_t n=0;
    
    while(1)
    {
        if(can_dev == RT_NULL)
        {
            rt_kprintf("can1 NOT fount 3\n");
            rt_thread_mdelay(100);
            continue ;
        }

        //接收一帧
        n =rt_device_read (can_dev,0,&msg ,sizeof(msg));

        if(n > 0)
        {
            rx_cnt++;

            if(rx_cnt <= 3)
            {
                rt_kprintf("RX id :%x  IDE : %d LEN: %d data: 02%x 02%x 02%x 02%x 02%x 02%x 02%x 02%x \n",
                msg.id,msg.ide ,msg.len,
                msg.data[0],msg.data[1],msg.data[2],msg.data[3],
                msg.data[4],msg.data[5],msg.data[6],msg.data[7]);
            }
            else if(rx_cnt % 1000 ==0 && rx_cnt != 0)
            {
                rt_uint16_t loss =tx_cnt  -rx_cnt ;
                rt_kprintf("RX total : %d loss : %d\n",rx_cnt,loss);    
            }
           
        }
         rt_thread_mdelay(1);
    }
}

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

    rt_kprintf ("cam_brust done \r\n");
    return 0;
}
MSH_CMD_EXPORT(can_burst , send N can frames in a loop);

int can_test_init(void )
{
    rt_err_t res;
    rt_uint32_t mode ;

    can1_hw_prepare();
    can_dev =rt_device_find (CAN_DEV_NAME);   

    if(can_dev == RT_NULL)
    {
        rt_kprintf("can1 NOT found1 !\n");

        return -RT_ERROR;
    }
    rt_kprintf("can1 found\n");

    res = rt_device_open(can_dev , RT_DEVICE_FLAG_INT_TX | RT_DEVICE_FLAG_INT_RX);
    if(res != RT_EOK)
    {
        rt_kprintf("open can1 failed : %d\n",res);
        return res;
    }

    rt_kprintf("can1 opened\n");
    mode =RT_CAN_MODE_LOOPBACK;
    res= rt_device_control(can_dev, RT_CAN_CMD_SET_MODE,(void *)mode);

    rt_kprintf ("set loopback : %d\n",res);

    res = rt_device_control (can_dev , RT_CAN_CMD_START,(void *)1);

    rt_thread_t tid = rt_thread_create("canrx",
                                        can_rx_thread_entry,
                                    RT_NULL,
                                1024,20,10);
    if(tid != RT_NULL)
    {
        rt_thread_startup(tid);
        rt_kprintf("canrx thread starup!\n");
    }
    else {
        rt_kprintf("canrx thread create failed ! \n");
    }

    return RT_EOK;
}

MSH_CMD_EXPORT(can_test_init,init can1 in loopback mode) ;
