
#ifndef W7_LOG_H
#define W7_LOG_H

#include "rtthread.h"
#include <stdarg.h>

#define LOG_TEXT_SIZE_MAX 48
#define LOG_LEVEL_ERR  0
#define LOG_LEVEL_WRN  1
#define LOG_LEVEL_INF  2 

struct log_msg
{
    rt_uint32_t log_tick;
    rt_uint8_t log_level ;
    rt_uint8_t log_length ;
    rt_uint8_t log_truncated ;

    char       text[LOG_TEXT_SIZE_MAX] ;
};

void log_put (rt_uint8_t level ,const char* fmt ,...);
rt_bool_t log_get (struct log_msg * out );

#endif
