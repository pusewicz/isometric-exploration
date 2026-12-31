#pragma once

#include <stdint.h>

#define CLOCK_MONOTONIC 1

struct timespec {
  int64_t tv_sec;
  int64_t tv_nsec;
};

int clock_gettime(int clock, struct timespec *time);
int sched_yield(void);
