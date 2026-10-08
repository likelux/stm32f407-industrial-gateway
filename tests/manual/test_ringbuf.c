#include <stdio.h> 
#include "ringbuf.h "

static int go_fail =0;

/* 复用 can_stats 测试里的 check_int 思路 */
static void check_int(const char *name, int got, int want)
{
    if (got == want )  {
        printf("PASS  %-24s , got = %d ,want = %d  \n",name ,got , want );
    }  else {
        printf("FAIL  %-24s , got = %d ,want = %d  \n",name ,got , want );
        go_fail =1;
    }
}

static void check_date (const char *name, uint8_t got, uint8_t want)
{
    if (got == want )  {
        printf("PASS  %-24s , got = %d ,want = %d  \n",name ,got , want );
    }  else {
        printf("FAIL  %-24s , got = %d ,want = %d  \n",name ,got , want );
        go_fail =1;
    }
}

int main(void )
{
    bool ok = false ;
    uint8_t b = 0; 

    //正常实例:正常进出
    printf("[case1 normal]\n");
    ringbuf_init();
    ringbuf_put('A');
    ringbuf_put ('B');
    ok=ringbuf_get (&b); 
    check_int("get_int1" ,ok ,true );
    check_date("get_date 1" ,b ,'A' );
    ok=ringbuf_get (&b); 
    check_int("get_int 1" ,ok ,true );
    check_date("get_date 2" ,b ,'B' );

    //空取
    printf ("case2  get on empty \n");
    ringbuf_init ();
    ok = ringbuf_get (&b);
    check_int ("get_int2 ", ok ,false );
    check_date ("get_date2 ", (uint8_t)ringbuf_count() , (uint8_t) 0);
    
    //满放
    printf("case3 put on full \n");
    for(int i = 0;i < 7 ;i++ )
    {
        ok =  ringbuf_put((uint8_t )i);
        check_int ("get_int3 " ,ok ,true );
    }
    ok = ringbuf_put ('A');
    check_int ("get_int3 " ,ok, false  );
    check_date ("get_date3 ",(uint8_t)ringbuf_count() , (uint8_t)7 ) ;

    //绕回
    printf("case4 warp-around \n");
    ringbuf_init();
    for(int i = 0;i < 7  ;i++ )
    {
        ok =  ringbuf_put((uint8_t )i);
        check_int ("get_int4 " ,ok ,true );
    }
    for(int i = 0;i < 3;i++ )
    {
        ok =  ringbuf_get(&b);
        check_int ("get_int4 " ,ok ,true );
        check_date ("get_date4 " ,b ,(uint8_t)i );
    }
    for(int i = 0;i < 3 ;i++ )
    {
        ok =  ringbuf_put((uint8_t )i);
        check_int ("get_int4 " ,ok ,true );
    }
    for(int i = 0;i < 7  ;i++ )
    {
        ok =  ringbuf_get(&b);
        check_int ("get_int4 " ,ok ,true );
        check_date ("get_date4 " ,b ,(uint8_t)i );
    }

    //攻击性，满不能判成空
    printf("case5  full can not be empty \n");
    ringbuf_init();
    for(int i = 0;i<7 ;i++ )
    {
        ok =  ringbuf_put((uint8_t )i);
        check_int ("get_int5 " ,ok ,true );
    }
    ok =  ringbuf_put('A');
    check_int ("8th on fail  " ,ok ,false );
    ok = ringbuf_get (&b);
    check_int("get ok " ,ok ,true  );
    check_date("frist " ,b ,(uint8_t)0 );

    if(go_fail  ) {
        printf("\nRESULT FAIL \n");
        return 1;
    }
    printf("\nRESULT TRUE  \n");
    return 0;
}
