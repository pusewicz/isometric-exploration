#include <windows.h>
#include <fcntl.h>
#include <io.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define FACTS_LIMIT 4096
#define REPORT_LIMIT 16384
#define PATH_LIMIT 4096
#define FRAMES_LIMIT 48
#define NAME_LIMIT 128
#define WATCH_VARIABLE L"DRY_FATHOM_CRASH_WATCH"

typedef struct {
  char facts[FACTS_LIMIT];
  char path[PATH_LIMIT];
} Shared;

static Shared *shared;

static const char *base_name(const char *path) {
  const char *slash = strrchr(path, '\\');
  return slash == NULL ? path : slash + 1;
}

static char *address_place(char *line) {
  char *named = strstr(line, " (0x");
  return named == NULL ? strstr(line, " 0x") : named + 1;
}

static void report_line(FILE *report, char *line, int *frames) {
  char *address_text = address_place(line);
  if (strncmp(line, "  #", 3) != 0 || address_text == NULL) {
    if (strcmp(line, "backtrace:") != 0 && (*frames == 0 || strncmp(line, "  [", 3) == 0)) {
      fprintf(report, "%s\n", line);
    }
    return;
  }
  if (*frames >= FRAMES_LIMIT) {
    return;
  }
  uintptr_t address = (uintptr_t)strtoull(strstr(address_text, "0x"), NULL, 16);
  if (*frames == 0) {
    fprintf(report, "\n%s\n", shared->facts);
  }
  *frames += 1;
  char name[NAME_LIMIT] = "";
  sscanf(line, "  #%*d %127[^ (]", name);
  if (strncmp(name, "0x", 2) == 0) {
    name[0] = 0;
  }
  HMODULE module = NULL;
  char path[PATH_LIMIT];
  DWORD flags = GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT;
  if (!GetModuleHandleExA(flags, (LPCSTR)address, &module) || GetModuleFileNameA(module, path, PATH_LIMIT) == 0) {
    fprintf(report, "unknown+0x%llx %s\n", (unsigned long long)address, name);
    return;
  }
  fprintf(report, "%s+0x%llx %s\n", base_name(path), (unsigned long long)(address - (uintptr_t)module), name);
}

static FILE *report_open(void) {
  WCHAR path[PATH_LIMIT];
  if (MultiByteToWideChar(CP_UTF8, 0, shared->path, -1, path, PATH_LIMIT) == 0) {
    return NULL;
  }
  return _wfopen(path, L"wb");
}

static void report_write(char *text) {
  char *start = strstr(text, "blood trap:");
  char *crash = strstr(text, "blood crash:");
  if (start == NULL || (crash != NULL && crash < start)) {
    start = crash;
  }
  FILE *report = start == NULL ? NULL : report_open();
  if (report == NULL) {
    return;
  }
  int frames = 0;
  char *rest = NULL;
  for (char *line = strtok_s(start, "\r\n", &rest); line != NULL; line = strtok_s(NULL, "\r\n", &rest)) {
    report_line(report, line, &frames);
  }
  if (frames == 0) {
    fprintf(report, "\n%s\n", shared->facts);
  }
  fclose(report);
}

static void watch(HANDLE input, HANDLE output) {
  static char text[REPORT_LIMIT + 1];
  size_t length = 0;
  char block[1024];
  DWORD count = 0;
  while (ReadFile(input, block, sizeof(block), &count, NULL) && count > 0) {
    DWORD written = 0;
    WriteFile(output, block, count, &written, NULL);
    bool crashed = strstr(text, "blood trap:") != NULL || strstr(text, "blood crash:") != NULL;
    size_t room = REPORT_LIMIT - length;
    if (count > room && !crashed) {
      size_t kept = REPORT_LIMIT / 2 < length ? REPORT_LIMIT / 2 : length;
      memmove(text, text + length - kept, kept);
      length = kept;
      room = REPORT_LIMIT - length;
    }
    size_t taken = count < room ? count : room;
    memcpy(text + length, block, taken);
    length += taken;
    text[length] = 0;
  }
  report_write(text);
}

__attribute__((constructor)) static void watch_start(void) {
  WCHAR value[64];
  DWORD length = GetEnvironmentVariableW(WATCH_VARIABLE, value, 64);
  if (length == 0 || length >= 64) {
    return;
  }
  SetConsoleCtrlHandler(NULL, TRUE);
  shared = MapViewOfFile((HANDLE)(uintptr_t)_wcstoui64(value, NULL, 16), FILE_MAP_READ, 0, 0, sizeof(Shared));
  if (shared != NULL) {
    watch(GetStdHandle(STD_INPUT_HANDLE), GetStdHandle(STD_ERROR_HANDLE));
  }
  ExitProcess(0);
}

static bool watcher_run(HANDLE input, HANDLE memory) {
  WCHAR program[PATH_LIMIT];
  WCHAR value[64];
  DWORD length = GetModuleFileNameW(NULL, program, PATH_LIMIT);
  if (length == 0 || length >= PATH_LIMIT) {
    return false;
  }
  _snwprintf_s(value, 64, _TRUNCATE, L"%llx", (unsigned long long)(uintptr_t)memory);
  STARTUPINFOW start = {.cb = sizeof(start), .dwFlags = STARTF_USESTDHANDLES, .hStdInput = input, .hStdError = GetStdHandle(STD_ERROR_HANDLE)};
  PROCESS_INFORMATION process = {0};
  SetEnvironmentVariableW(WATCH_VARIABLE, value);
  bool started = CreateProcessW(program, NULL, NULL, NULL, TRUE, CREATE_NO_WINDOW, NULL, NULL, &start, &process);
  SetEnvironmentVariableW(WATCH_VARIABLE, NULL);
  if (started) {
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
  }
  return started;
}

bool crash_watch(const char *path_text, size_t path_length) {
  if (shared != NULL || path_length >= PATH_LIMIT) {
    return false;
  }
  SECURITY_ATTRIBUTES inherited = {.nLength = sizeof(inherited), .bInheritHandle = TRUE};
  HANDLE memory = CreateFileMappingW(INVALID_HANDLE_VALUE, &inherited, PAGE_READWRITE, 0, sizeof(Shared), NULL);
  if (memory == NULL) {
    return false;
  }
  HANDLE read_end = NULL;
  HANDLE write_end = NULL;
  shared = MapViewOfFile(memory, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(Shared));
  if (shared == NULL || !CreatePipe(&read_end, &write_end, &inherited, 0)) {
    CloseHandle(memory);
    shared = NULL;
    return false;
  }
  memcpy(shared->path, path_text, path_length);
  shared->path[path_length] = 0;
  SetHandleInformation(write_end, HANDLE_FLAG_INHERIT, 0);
  bool started = watcher_run(read_end, memory);
  CloseHandle(read_end);
  CloseHandle(memory);
  if (!started) {
    CloseHandle(write_end);
    shared = NULL;
    return false;
  }
  fflush(NULL);
  int file = _open_osfhandle((intptr_t)write_end, _O_BINARY);
  if (file >= 0) {
    _dup2(file, 2);
  }
  SetStdHandle(STD_ERROR_HANDLE, write_end);
  return true;
}

void crash_facts(const char *text, size_t length) {
  if (shared == NULL) {
    return;
  }
  length = length < FACTS_LIMIT - 1 ? length : FACTS_LIMIT - 1;
  memcpy(shared->facts, text, length);
  shared->facts[length] = 0;
}

void crash_memory(void) {
  *(volatile int *)(uintptr_t)16 = 1;
}
