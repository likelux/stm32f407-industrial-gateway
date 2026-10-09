#ifndef RINGBUF_H
#define RINGBUF_H

#include <stdint.h>
#include <stdbool.h>
//宏定义：数组大小

#define  ringbuf_num  8   

//需要的函数API
void ringbuf_init();
bool ringbuf_put (uint8_t num);
bool ringbuf_get(uint8_t *num);
uint8_t ringbuf_count ();
uint8_t ringbuf_capacity ();

#endif // !1
