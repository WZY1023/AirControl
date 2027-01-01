#include <stdint.h>
int smcOpen(void);
int smcRead(uint32_t key, uint32_t type);
uint32_t smcIndex(int index);
int smcWrite(uint32_t key, int value);
