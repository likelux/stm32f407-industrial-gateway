/*
 * can_stats 的单元测试（Ceedling / Unity 版）
 * ---------------------------------------------------------------------------
 * 这一份运行在【PC 上】，而它测的源码（can_stats.c）就是【板子上跑的同一份】。
 * 这就是"业务逻辑与硬件解耦"的价值：改逻辑先在 PC 上几秒钟验证完，再上板。
 *
 * 当前状态：这里只有 2 个"冒烟测试"，用来证明整条流水线通了
 *           （配置 -> 编到真源码 -> 跑 -> 出报告）。
 *
 * >>> 你的任务：把 tests/manual/test_can_stats.c 里那 9 个断言，
 *     改写成下面这种 Unity 形式，补到这个文件里。 <<<
 *
 * Unity 常用断言（对照你手写版的 PASS/FAIL）：
 *   TEST_ASSERT_EQUAL_INT(expected, actual)          整数相等
 *   TEST_ASSERT_EQUAL_UINT32(expected, actual)       无符号 32 位相等
 *   TEST_ASSERT_TRUE(cond) / TEST_ASSERT_FALSE(cond) 布尔
 *   TEST_ASSERT_EQUAL_STRING(expected, actual)       字符串
 *
 * 重要差别：手写版是你自己 printf + 判 g_fail；
 *           Unity 版由框架接管 —— 断言失败会自动打印文件名/行号/期望值/实际值，
 *           并且让 ceedling 返回非 0 退出码（CI 靠这个判断红绿）。
 * ---------------------------------------------------------------------------
 */

#include "unity.h"
#include "can_stats.h"

/* 每个测试用例前后自动执行：保证用例之间互不污染 */
void setUp(void)
{
    can_stats_reset();
}

void tearDown(void)
{
}

/* --- 冒烟测试 1：正常路径（发 10 收 9，应丢 1） --- */
void test_loss_normal_case(void)
{
    for (int i = 0; i < 10; i++) can_stats_on_tx();
    for (int i = 0; i < 9;  i++) can_stats_on_rx();

    TEST_ASSERT_EQUAL_UINT32(10, can_stats_get_tx());
    TEST_ASSERT_EQUAL_UINT32(9,  can_stats_get_rx());
    TEST_ASSERT_EQUAL_INT(1, can_stats_loss());
}

/* --- 冒烟测试 2：异常路径（收到的比发的多，应返回负数而不是下溢） --- */
void test_loss_negative_when_rx_exceeds_tx(void)
{
    for (int i = 0; i < 5; i++) can_stats_on_tx();
    for (int i = 0; i < 8; i++) can_stats_on_rx();

    TEST_ASSERT_EQUAL_INT(-3, can_stats_loss());
}

/* --- 冒烟测试 3：边界（什么都没发生） --- */
void test_loss_zero_when_nothing_happened(void)
{
    TEST_ASSERT_EQUAL_UINT32(0, can_stats_get_tx());
    TEST_ASSERT_EQUAL_UINT32(0, can_stats_get_rx());
    TEST_ASSERT_EQUAL_INT(0, can_stats_loss());
}
