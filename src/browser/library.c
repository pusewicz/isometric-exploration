typedef __SIZE_TYPE__ size_t;

extern void *blood_alloc(size_t size, size_t align);
extern void blood_free(void *memory, size_t size);
extern void b3SetAllocator(void *(*take)(int, int), void (*drop)(void *));

#pragma clang attribute push(__attribute__((no_builtin)), apply_to = function)

typedef struct {
  void *memory;
  size_t size;
} Block;

static void *block_take(int bytes, int align_bytes) {
  size_t size = bytes;
  size_t align = align_bytes;
  size_t space = align > 16 ? align : 16;
  size_t total = size + 2 * space;
  unsigned char *memory = blood_alloc(total, 16);
  if (!memory) {
    return 0;
  }
  unsigned char *place = (unsigned char *)(((size_t)memory + 2 * space - 1) & ~(space - 1));
  ((Block *)place)[-1] = (Block){memory, total};
  return place;
}

static void block_drop(void *memory) {
  if (memory) {
    Block block = ((Block *)memory)[-1];
    blood_free(block.memory, block.size);
  }
}

__attribute__((constructor)) static void physics_memory(void) {
  b3SetAllocator(block_take, block_drop);
}

void *aligned_alloc(size_t align, size_t size) {
  return 0;
}

char *strncpy(char *to, const char *from, size_t size) {
  size_t index = 0;
  for (; index < size && from[index]; index += 1) {
    to[index] = from[index];
  }
  for (; index < size; index += 1) {
    to[index] = 0;
  }
  return to;
}

void qsort(void *items, size_t count, size_t size, int (*compare)(const void *, const void *)) {
  unsigned char *bytes = items;
  for (size_t first = 1; first < count; first += 1) {
    for (size_t place = first; place > 0 && compare(bytes + (place - 1) * size, bytes + place * size) > 0; place -= 1) {
      for (size_t index = 0; index < size; index += 1) {
        unsigned char kept = bytes[place * size + index];
        bytes[place * size + index] = bytes[(place - 1) * size + index];
        bytes[(place - 1) * size + index] = kept;
      }
    }
  }
}

int __isnanf(float value) {
  return value != value;
}

int __isinff(float value) {
  return value - value != value - value && value == value;
}

int vsnprintf(char *text, size_t size, const char *format, __builtin_va_list values) {
  if (size) {
    text[0] = 0;
  }
  return 0;
}

int vfprintf(void *file, const char *format, __builtin_va_list values) {
  return 0;
}

#pragma clang attribute pop
