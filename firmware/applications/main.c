/*
 * Copyright (c) 2006-2021, RT-Thread Development Team
 *
 * SPDX-License-Identifier: Apache-2.0
 *
 * Change Logs:
 * Date           Author       Notes
 * 2018-11-06     SummerGift   first version
 * 2018-11-19     flybreak     add stm32f407-atk-explorer bsp
 * 2023-12-03     Meco Man     support nano version
 */

#include <board.h>
#include <rtthread.h>
#include <drv_gpio.h>
#ifndef RT_USING_NANO
#include <rtdevice.h>
#endif /* RT_USING_NANO */

#include "w7_log.h"
//#include "test.h"

/* defined the LED0 pin: PF9 */
#define LED0_PIN    GET_PIN(F, 9)
#define KEY0_PIN    GET_PIN(E, 4)

static rt_sem_t my_sem;

static void key0_irq_cb(void *args)
{
  rt_sem_release(my_sem);
}

static void my_thread_entry(void *param)
{
	
    while(1)
    {
			rt_sem_take(my_sem,RT_WAITING_FOREVER);

      rt_kprintf ("key0_pin !\n");
     while(rt_pin_read(KEY0_PIN)==0)
      {
        rt_thread_mdelay(50);
      }
    }
}

int main(void)
{
    rt_thread_t tid;
    //test_init();
    /* set LED0 pin mode to output */
    rt_pin_mode (LED0_PIN ,PIN_MODE_OUTPUT);
		rt_pin_mode (KEY0_PIN ,PIN_MODE_INPUT_PULLUP);
    rt_pin_attach_irq(KEY0_PIN,PIN_IRQ_MODE_FALLING,key0_irq_cb,RT_NULL);
    rt_pin_irq_enable(KEY0_PIN,PIN_IRQ_ENABLE );

		my_sem = rt_sem_create ("mysem",0,RT_IPC_FLAG_FIFO );
	  if(my_sem == RT_NULL ) 
		{
			rt_kprintf ( " sem create failed!\n" );
			while(1) {rt_thread_mdelay (500); }
		}
		rt_kprintf ("sem ok \n"); 
    tid = rt_thread_create("myt",
                            my_thread_entry,
                            RT_NULL,
                            1024,20,10);

    if(tid==RT_NULL)
    {
        rt_kprintf("create thread failed!\n");
        while(1) {rt_thread_mdelay(500);}

    }
    
    rt_thread_startup(tid);

    while (1)
    {
        rt_pin_write(LED0_PIN, PIN_HIGH);
        rt_thread_mdelay(500);
        rt_pin_write(LED0_PIN, PIN_LOW);
        rt_thread_mdelay(500);
			
			//rt_sem_release(my_sem );
    }
}

static int sem_burst(int argc,char **argv)
{
	for(int i =0 ;i<10 ;i++)
	{
		rt_sem_release (my_sem ) ;
	}
	rt_kprintf ("release 10 \n") ;
	return 0;
}

MSH_CMD_EXPORT (sem_burst ,release sem 10 time );

