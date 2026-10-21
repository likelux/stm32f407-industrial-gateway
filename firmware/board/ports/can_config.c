#include <board.h>

#ifdef  BSP_USING_CAN1

void HAL_CAN_MspInit(CAN_HandleTypeDef * hcan)
{
	GPIO_InitTypeDef GPIO_InitStructure ={0} ;

	if(hcan->Instance  == CAN1 )
	{
		__HAL_RCC_CAN1_CLK_ENABLE();
		__HAL_RCC_GPIOA_CLK_ENABLE();
		
		GPIO_InitStructure.Pin=GPIO_PIN_11 | GPIO_PIN_12;
		GPIO_InitStructure.Mode =GPIO_MODE_AF_PP;
		GPIO_InitStructure.Pull =GPIO_PULLUP;
		GPIO_InitStructure.Speed =GPIO_SPEED_FREQ_VERY_HIGH;
		GPIO_InitStructure.Alternate =GPIO_AF9_CAN1 ;
		
		HAL_GPIO_Init (GPIOA,&GPIO_InitStructure );
	}
}
#endif 
