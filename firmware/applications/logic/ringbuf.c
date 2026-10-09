#include "ringbuf.h"

static int shuzu[ ringbuf_num ];
static uint8_t w_num , r_num;

void ringbuf_init(void )
{
    w_num = 0 ;
    r_num = 0 ;
}

bool ringbuf_put(uint8_t num)
{
    if((w_num + 1) % 8 == r_num ) return false ;

    shuzu [ w_num ] = num ;
    w_num = ( w_num + 1 ) % 8;

    return true ;
}

bool ringbuf_get ( uint8_t *num  ) 
{
    if(r_num == w_num ) return false ;

    *num = shuzu [r_num ];
    r_num = ( r_num + 1 ) % 8;
    return  true ;
}

uint8_t ringbuf_count (void )
{
    return ((int ) w_num - (int ) r_num + ringbuf_num) % ringbuf_num;
}

uint8_t ringbuf_capacity (void  )
{
    return ringbuf_num;
}
