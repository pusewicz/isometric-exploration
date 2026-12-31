#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef uint32_t (*Call)(uint32_t, uint64_t);

static Call newest;

uint32_t library_open(const char *path, size_t length, uint64_t exchange) {
  char name[4096];
  if (length >= sizeof name) return 1;
  memcpy(name, path, length);
  name[length] = 0;
  void *library = dlopen(name, RTLD_NOW | RTLD_LOCAL);
  if (!library) {
    fprintf(stderr, "%s\n", dlerror());
    return 1;
  }
  Call found = (Call)dlsym(library, "module_call");
  if (!found || found(0, exchange) != 0) return 1;
  newest = found;
  return 0;
}

uint32_t library_call(uint32_t which, uint64_t handle) { return newest ? newest(which, handle) : 1; }
