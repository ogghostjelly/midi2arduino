#include "data.h"
#include "lzw_decomp.h"
#include "pgmspace.h"
#include "synth.h"

#define SPEAKER_PIN_A 11
#define SPEAKER_PIN_B 3

#define BLUE 12
#define RED 10
#define YELLOW 8
#define GREEN 9

synth_t synth_from_audio_data() {
    lzw_slice_t data =
        lzw_slice_create(PGM_SIZEOF(audio_data), (void *)PGM_PTR(audio_data));
    return synth_create(data, P2_SAMPLE_RATE, PGM_PTR(frequency_table),
                        PGM_PTR(sin_table));
}

static volatile synth_t synth;

ISR(TIMER1_COMPA_vect) {
    uint16_t sample = synth_next((synth_t *)&synth);
    OCR2A = sample >> 8;
    OCR2B = sample & 0xff;
}

void setupTimer1();
void setupTimer2();

void setup() {
    synth = synth_from_audio_data();

    pinMode(LED_BUILTIN, OUTPUT);
    pinMode(SPEAKER_PIN_A, OUTPUT);
    pinMode(SPEAKER_PIN_B, OUTPUT);

    pinMode(RED, OUTPUT);
    pinMode(YELLOW, OUTPUT);
    pinMode(GREEN, OUTPUT);
    pinMode(BLUE, OUTPUT);

    // Timer 1 will step through our audio samples at a speed of
    // `sample_rate`. It will modify the OCR2A register. Timer 2 will
    // generate the PWM signals using OCR2A.
    setupTimer1();
    setupTimer2();
}

int i = 0;
int colors[] = {RED, YELLOW, GREEN, BLUE};

void loop() {
    for (uint8_t i = 0; i < 4; i++) {
        digitalWrite(colors[i], LOW);
    }

    digitalWrite(colors[i], HIGH);
    i = (i + 1) & 0b11;

    delay(100);
}

void setupTimer1() {
    // disable interrupts temporarily.
    cli();

    TCCR1A = 0;
    TCCR1B = 0;

    // turn on CTC (Clear Timer on Compare match) for timer 1
    TCCR1A &= ~_BV(WGM10);
    TCCR1A &= ~_BV(WGM11);
    TCCR1B |= _BV(WGM12);
    TCCR1B &= ~_BV(WGM13);

    // no prescaler.
    TCCR1B |= _BV(CS10);
    TCCR1B &= ~_BV(CS11);
    TCCR1B &= ~_BV(CS12);

    // set compare register to go at the speed of sample rate.
    OCR1A = F_CPU / SAMPLE_RATE - 1;

    // enable interrupts when timer_value == OCR1A
    TIMSK1 |= _BV(OCIE1A);

    // re-enable interrupts.
    sei();
}

void setupTimer2() {
    TCCR2A = 0;
    TCCR2B = 0;

    // use internal clock for timer 2
    ASSR &= ~_BV(EXCLK); // do not use external clock
    ASSR &= ~_BV(AS2);   // do not use asynchronous clock

    // turn on fast PWM mode for timer 2.
    TCCR2A |= _BV(WGM20);
    TCCR2A |= _BV(WGM21);
    TCCR2B &= ~_BV(WGM22);

    // turn on non-inverting mode.
    // output on pin 11 will be high when timer_value < OCR2A and low when
    // timer_value >= OCR2A
    TCCR2A &= ~_BV(COM2A0);
    TCCR2A |= _BV(COM2A1);

    // same as before but for pin 3 and OCR2B
    TCCR2A &= ~_BV(COM2B0);
    TCCR2A |= _BV(COM2B1);

    // no prescaler.
    TCCR2B |= _BV(CS20);
    TCCR2B &= ~_BV(CS21);
    TCCR2B &= ~_BV(CS22);
}
