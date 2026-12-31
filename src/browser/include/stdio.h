#pragma once

#include <stdarg.h>
#include <stddef.h>

typedef struct File FILE;

#define SEEK_SET 0
#define SEEK_END 2
#define stdout ((FILE *)2)

FILE *fopen(const char *path, const char *mode);
int fclose(FILE *file);
int fseek(FILE *file, long offset, int from);
long ftell(FILE *file);
size_t fread(void *data, size_t size, size_t count, FILE *file);
size_t fwrite(const void *data, size_t size, size_t count, FILE *file);
int fscanf(FILE *restrict file, const char *restrict format, ...);
int vfprintf(FILE *file, const char *format, va_list values);
int vsnprintf(char *text, size_t size, const char *format, va_list values);

static inline int snprintf(char *text, size_t size, const char *format, ...) {
  va_list values;
  va_start(values, format);
  int length = vsnprintf(text, size, format, values);
  va_end(values);
  return length;
}

static inline int fprintf(FILE *file, const char *format, ...) {
  va_list values;
  va_start(values, format);
  int length = vfprintf(file, format, values);
  va_end(values);
  return length;
}

static inline int printf(const char *format, ...) {
  va_list values;
  va_start(values, format);
  int length = vfprintf(stdout, format, values);
  va_end(values);
  return length;
}
