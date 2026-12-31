#pragma once

#include <stdbool.h>

#define INFINITY (1.0 / 0.0)
#define NAN (0.0 / 0.0)

float sqrtf(float value);
float cosf(float value);
float sinf(float value);
float acosf(float value);
float atan2f(float up, float across);
float floorf(float value);
float ceilf(float value);
float fabsf(float value);
float powf(float value, float power);
float fmodf(float value, float divisor);
float remainderf(float value, float divisor);
double floor(double value);
double ceil(double value);
double sqrt(double value);
double fabs(double value);
int abs(int value);

bool __isnanf(float value);
bool __isinff(float value);

#define isnan(value) __isnanf((float)(value))
#define isinf(value) __isinff((float)(value))
