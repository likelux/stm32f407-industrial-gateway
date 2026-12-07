#include "test.h"

/*static void log_test_entry(void *parameter)
{
    const char *tag = (const char*) parameter ;

    rt_uint32_t i;

    for(i=0 ; i<1000 ; i++)
    {
        log_put (LOG_LEVEL_INF ,"%s %u", tag,i);
        rt_thread_mdelay(1);
    }
    log_put(LOG_LEVEL_WRN,"llllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllll");
    while (1) {rt_thread_mdelay(1000);}
*/

/*void test_init (void )
{
    rt_thread_t t= rt_thread_create ("logA" ,log_test_entry ,"A",1024,12,10);
    rt_thread_startup (t);
    t= rt_thread_create ("logB" ,log_test_entry ,"B",1024,12,10);   
    rt_thread_startup (t);
    //rt_thread_t t= rt_thread_create ("logC ",log_test_entry ,"c",1024,12,10);
    //rt_thread_startup (t);
*/