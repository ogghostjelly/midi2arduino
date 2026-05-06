#ifndef HEADER_H_VIRT_ARDUINO
#define HEADER_H_VIRT_ARDUINO

#include <stdbool.h>
#include <stdint.h>

void setup();

void ISR_TIMER1_COMPA_vect();

uint8_t test_getOCR2A();
uint8_t test_getOCR2B();
unsigned int test_get_SAMPLE_RATE();
bool test_synth_cont();
void test_sanity_check();

#endif // HEADER_H