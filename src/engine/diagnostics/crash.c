#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

#define FACTS_LIMIT 4096
#define REPORT_LIMIT 16384
#define PATH_LIMIT 4096
#define FRAMES_LIMIT 48
#define NAME_LIMIT 128

static char *facts;

static void write_all(int file, const char *text, size_t length) {
  while (length > 0) {
    ssize_t written = write(file, text, length);
    if (written <= 0) {
      return;
    }
    text += written;
    length -= (size_t)written;
  }
}

static const char *base_name(const char *path) {
  const char *slash = strrchr(path, '/');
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
  uintptr_t address = (uintptr_t)strtoull(address_text + 1, NULL, 16);
  if (*frames == 0) {
    fprintf(report, "\n%s\n", facts);
  }
  *frames += 1;
  char name[NAME_LIMIT] = "";
  sscanf(line, "  #%*d %127[^ (]", name);
  Dl_info info;
  if (dladdr((void *)address, &info) == 0 || info.dli_fname == NULL) {
    fprintf(report, "unknown+0x%llx\n", (unsigned long long)address);
    return;
  }
  uintptr_t offset = address - (uintptr_t)info.dli_fbase;
  fprintf(report, "%s+0x%llx %s\n", base_name(info.dli_fname), (unsigned long long)offset, strncmp(name, "0x", 2) != 0 ? name : info.dli_sname == NULL ? "" : info.dli_sname);
}

static void report_write(const char *path, char *text) {
  char *start = strstr(text, "blood trap:");
  char *crash = strstr(text, "blood crash:");
  if (start == NULL || (crash != NULL && crash < start)) {
    start = crash;
  }
  if (start == NULL) {
    return;
  }
  FILE *report = fopen(path, "w");
  if (report == NULL) {
    return;
  }
  int frames = 0;
  char *rest = NULL;
  for (char *line = strtok_r(start, "\n", &rest); line != NULL; line = strtok_r(NULL, "\n", &rest)) {
    report_line(report, line, &frames);
  }
  if (frames == 0) {
    fprintf(report, "\n%s\n", facts);
  }
  fclose(report);
}

static void watch(int input, int output, const char *path) {
  static char text[REPORT_LIMIT + 1];
  size_t length = 0;
  char block[1024];
  signal(SIGINT, SIG_IGN);
  signal(SIGTERM, SIG_IGN);
  signal(SIGHUP, SIG_IGN);
  signal(SIGPIPE, SIG_IGN);
  for (;;) {
    ssize_t count = read(input, block, sizeof(block));
    if (count <= 0) {
      break;
    }
    write_all(output, block, (size_t)count);
    bool crashed = strstr(text, "blood trap:") != NULL || strstr(text, "blood crash:") != NULL;
    size_t room = REPORT_LIMIT - length;
    if ((size_t)count > room && !crashed) {
      size_t kept = REPORT_LIMIT / 2 < length ? REPORT_LIMIT / 2 : length;
      memmove(text, text + length - kept, kept);
      length = kept;
      room = REPORT_LIMIT - length;
    }
    size_t taken = (size_t)count < room ? (size_t)count : room;
    memcpy(text + length, block, taken);
    length += taken;
    text[length] = 0;
  }
  report_write(path, text);
}

bool crash_watch(const char *path_text, size_t path_length) {
  char path[PATH_LIMIT];
  if (facts != NULL || path_length >= PATH_LIMIT) {
    return false;
  }
  memcpy(path, path_text, path_length);
  path[path_length] = 0;
  int ends[2];
  facts = mmap(NULL, FACTS_LIMIT, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
  if (facts == MAP_FAILED || pipe(ends) != 0) {
    facts = NULL;
    return false;
  }
  fflush(NULL);
  pid_t first = fork();
  if (first < 0) {
    close(ends[0]);
    close(ends[1]);
    return false;
  }
  if (first == 0) {
    if (fork() == 0) {
      close(ends[1]);
      close(STDIN_FILENO);
      close(STDOUT_FILENO);
      watch(ends[0], STDERR_FILENO, path);
    }
    _exit(0);
  }
  waitpid(first, NULL, 0);
  close(ends[0]);
  dup2(ends[1], STDERR_FILENO);
  close(ends[1]);
  return true;
}

void crash_facts(const char *text, size_t length) {
  if (facts == NULL) {
    return;
  }
  length = length < FACTS_LIMIT - 1 ? length : FACTS_LIMIT - 1;
  memcpy(facts, text, length);
  facts[length] = 0;
}

void crash_memory(void) {
  *(volatile int *)(uintptr_t)16 = 1;
}
