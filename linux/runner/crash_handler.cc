#include "crash_handler.h"

#include <dirent.h>
#include <errno.h>
#include <execinfo.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <mutex>
#include <string>
#include <vector>

#ifndef APPLICATION_ID
#define APPLICATION_ID "com.tomadoi.app.sardry"
#endif

namespace {

constexpr int kMaxCrashLogFiles = 20;
constexpr size_t kPathBufferSize = 4096;
constexpr int kMaxBacktraceFrames = 64;

std::atomic<bool> g_enabled{false};
std::atomic<const char*> g_directory{nullptr};
std::atomic<const char*> g_app_info{nullptr};
std::mutex g_configure_mutex;
std::atomic_flag g_in_handler = ATOMIC_FLAG_INIT;

alignas(16) char g_alt_stack[64 * 1024];

void StoreImmutableString(std::atomic<const char*>* target, const char* value) {
  if (value == nullptr) return;
  const char* current = target->load(std::memory_order_acquire);
  if (current != nullptr && std::strcmp(current, value) == 0) return;
  const size_t length = std::strlen(value);
  char* copy = new char[length + 1];
  std::memcpy(copy, value, length + 1);
  target->store(copy, std::memory_order_release);
}

void WriteAll(int fd, const char* data, size_t length) {
  while (length > 0) {
    const ssize_t written = write(fd, data, length);
    if (written < 0) {
      if (errno == EINTR) continue;
      return;
    }
    if (written == 0) return;
    data += written;
    length -= static_cast<size_t>(written);
  }
}

void WriteCString(int fd, const char* text) {
  if (text == nullptr) return;
  WriteAll(fd, text, std::strlen(text));
}

void WriteUnsigned(int fd, unsigned long long value) {
  char buffer[32];
  size_t index = sizeof(buffer);
  do {
    buffer[--index] = static_cast<char>('0' + (value % 10));
    value /= 10;
  } while (value > 0 && index > 0);
  WriteAll(fd, buffer + index, sizeof(buffer) - index);
}

void WritePadded(char* out, unsigned long long value, int width) {
  for (int i = width - 1; i >= 0; --i) {
    out[i] = static_cast<char>('0' + (value % 10));
    value /= 10;
  }
}

bool EnsureDirectory(const std::string& path) {
  if (path.empty()) return false;
  std::string current;
  size_t start = 0;
  if (path[0] == '/') {
    current = "/";
    start = 1;
  }
  while (start <= path.size()) {
    const size_t slash = path.find('/', start);
    const std::string part =
        path.substr(start, slash == std::string::npos ? std::string::npos
                                                      : slash - start);
    if (!part.empty()) {
      if (!current.empty() && current.back() != '/') current += '/';
      current += part;
      if (mkdir(current.c_str(), 0700) != 0 && errno != EEXIST) {
        return false;
      }
    }
    if (slash == std::string::npos) break;
    start = slash + 1;
  }
  return true;
}

bool WriteEnabledMarker(const std::string& directory) {
  if (!EnsureDirectory(directory)) return false;
  const std::string marker = directory + "/.enabled";
  const int fd = open(marker.c_str(),
                      O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
  if (fd < 0) return false;
  WriteAll(fd, "1", 1);
  close(fd);
  return true;
}

bool IsAsciiDigit(char c) { return c >= '0' && c <= '9'; }

struct CrashLogEntry {
  std::string name;
  uint64_t timestamp;
  uint64_t sequence;
};

// crash_YYYYMMDD_HHMMSS_mmm_<lowercase source>[_<digits>].log のみを許可する。
bool ParseCrashLogName(const std::string& name,
                       uint64_t* timestamp,
                       uint64_t* sequence) {
  const size_t kPrefixLength = 6;
  const size_t kMinLength =
      kPrefixLength + 8 + 1 + 6 + 1 + 3 + 1 + 1 + 4;
  if (name.size() < kMinLength) return false;
  if (name.compare(0, kPrefixLength, "crash_") != 0) return false;

  uint64_t ts = 0;
  size_t pos = kPrefixLength;
  const size_t date_start = pos;
  for (int i = 0; i < 8; ++i) {
    if (!IsAsciiDigit(name[pos + i])) return false;
  }
  pos += 8;
  if (name[pos++] != '_') return false;
  const size_t time_start = pos;
  for (int i = 0; i < 6; ++i) {
    if (!IsAsciiDigit(name[pos + i])) return false;
  }
  pos += 6;
  if (name[pos++] != '_') return false;
  const size_t millis_start = pos;
  for (int i = 0; i < 3; ++i) {
    if (!IsAsciiDigit(name[pos + i])) return false;
  }
  pos += 3;
  if (name[pos++] != '_') return false;

  const size_t source_start = pos;
  while (pos < name.size() && name[pos] >= 'a' && name[pos] <= 'z') ++pos;
  if (pos == source_start) return false;

  uint64_t seq = 0;
  if (pos < name.size() && name[pos] == '_') {
    ++pos;
    const size_t digits_start = pos;
    while (pos < name.size() && IsAsciiDigit(name[pos])) {
      const uint64_t digit = static_cast<uint64_t>(name[pos] - '0');
      if (seq > (std::numeric_limits<uint64_t>::max() - digit) / 10) {
        return false;
      }
      seq = seq * 10 + digit;
      ++pos;
    }
    if (pos == digits_start) return false;
  }
  if (name.size() - pos != 4) return false;
  if (name.compare(pos, 4, ".log") != 0) return false;

  const size_t date_end = date_start + 8;
  const size_t time_end = time_start + 6;
  const size_t millis_end = millis_start + 3;
  for (size_t i = date_start; i < date_end; ++i) {
    ts = ts * 10 + static_cast<uint64_t>(name[i] - '0');
  }
  for (size_t i = time_start; i < time_end; ++i) {
    ts = ts * 10 + static_cast<uint64_t>(name[i] - '0');
  }
  for (size_t i = millis_start; i < millis_end; ++i) {
    ts = ts * 10 + static_cast<uint64_t>(name[i] - '0');
  }

  *timestamp = ts;
  *sequence = seq;
  return true;
}

void RotateCrashLogs(const std::string& directory) {
  DIR* dir = opendir(directory.c_str());
  if (dir == nullptr) return;
  std::vector<CrashLogEntry> entries;
  while (dirent* entry = readdir(dir)) {
    const char* name = entry->d_name;
    uint64_t timestamp = 0;
    uint64_t sequence = 0;
    if (!ParseCrashLogName(name, &timestamp, &sequence)) continue;
    const std::string full = directory + "/" + name;
    struct stat info;
    if (lstat(full.c_str(), &info) != 0) continue;
    if (!S_ISREG(info.st_mode)) continue;
    entries.push_back({name, timestamp, sequence});
  }
  closedir(dir);
  std::sort(entries.begin(), entries.end(),
            [](const CrashLogEntry& a, const CrashLogEntry& b) {
              if (a.timestamp != b.timestamp) {
                return a.timestamp < b.timestamp;
              }
              if (a.sequence != b.sequence) return a.sequence < b.sequence;
              return a.name < b.name;
            });
  if (entries.size() <= static_cast<size_t>(kMaxCrashLogFiles)) return;
  const size_t excess = entries.size() - kMaxCrashLogFiles;
  for (size_t i = 0; i < excess; ++i) {
    const std::string full = directory + "/" + entries[i].name;
    unlink(full.c_str());
  }
}

// UTC の日時を純粋な整数計算で求める（gmtime 等は使わない）。
void ComputeUtc(int64_t epoch_seconds,
                int64_t nanos,
                char date_digits[8],
                char time_digits[6],
                char millis_digits[3],
                char* display_time,
                size_t display_size) {
  int64_t days = epoch_seconds / 86400;
  int64_t seconds_of_day = epoch_seconds % 86400;
  if (seconds_of_day < 0) {
    seconds_of_day += 86400;
    days -= 1;
  }
  const unsigned hour = static_cast<unsigned>(seconds_of_day / 3600);
  const unsigned minute = static_cast<unsigned>((seconds_of_day % 3600) / 60);
  const unsigned second = static_cast<unsigned>(seconds_of_day % 60);
  const unsigned millis = static_cast<unsigned>(nanos / 1000000);

  // Howard Hinnant の civil_from_days アルゴリズム。
  const int64_t z = days + 719468;
  const int64_t era = (z >= 0 ? z : z - 146096) / 146097;
  const unsigned doe = static_cast<unsigned>(z - era * 146097);
  const unsigned yoe =
      (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
  int64_t year = static_cast<int64_t>(yoe) + era * 400;
  const unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
  const unsigned mp = (5 * doy + 2) / 153;
  const unsigned day = doy - (153 * mp + 2) / 5 + 1;
  const unsigned month = mp < 10 ? mp + 3 : mp - 9;
  if (month <= 2) year += 1;

  WritePadded(date_digits, static_cast<unsigned long long>(year), 4);
  WritePadded(date_digits + 4, month, 2);
  WritePadded(date_digits + 6, day, 2);
  WritePadded(time_digits, hour, 2);
  WritePadded(time_digits + 2, minute, 2);
  WritePadded(time_digits + 4, second, 2);
  WritePadded(millis_digits, millis, 3);

  // "YYYY-MM-DD HH:MM:SS.mmm UTC"
  if (display_size >= 28) {
    std::memcpy(display_time, date_digits, 4);
    display_time[4] = '-';
    std::memcpy(display_time + 5, date_digits + 4, 2);
    display_time[7] = '-';
    std::memcpy(display_time + 8, date_digits + 6, 2);
    display_time[10] = ' ';
    std::memcpy(display_time + 11, time_digits, 2);
    display_time[13] = ':';
    std::memcpy(display_time + 14, time_digits + 2, 2);
    display_time[16] = ':';
    std::memcpy(display_time + 17, time_digits + 4, 2);
    display_time[19] = '.';
    std::memcpy(display_time + 20, millis_digits, 3);
    std::memcpy(display_time + 23, " UTC", 4);
    display_time[27] = '\0';
  } else if (display_size > 0) {
    display_time[0] = '\0';
  }
}

void WriteCrashReport(int signal_number) {
  const char* directory = g_directory.load(std::memory_order_acquire);
  if (directory == nullptr || directory[0] == '\0') return;

  struct timespec now;
  if (clock_gettime(CLOCK_REALTIME, &now) != 0) return;

  char date_digits[8];
  char time_digits[6];
  char millis_digits[3];
  char display_time[28];
  ComputeUtc(static_cast<int64_t>(now.tv_sec),
             static_cast<int64_t>(now.tv_nsec),
             date_digits,
             time_digits,
             millis_digits,
             display_time,
             sizeof(display_time));

  // ファイル名: crash_YYYYMMDD_HHMMSS_mmm_linux[_seq].log
  char name[128];
  size_t pos = 0;
  const char prefix[] = "crash_";
  std::memcpy(name + pos, prefix, 6);
  pos += 6;
  std::memcpy(name + pos, date_digits, 8);
  pos += 8;
  name[pos++] = '_';
  std::memcpy(name + pos, time_digits, 6);
  pos += 6;
  name[pos++] = '_';
  std::memcpy(name + pos, millis_digits, 3);
  pos += 3;
  const char suffix[] = "_linux";
  std::memcpy(name + pos, suffix, 6);
  pos += 6;

  const size_t directory_length = std::strlen(directory);
  if (directory_length + 1 + sizeof(name) + 8 >= kPathBufferSize) return;

  int fd = -1;
  for (int seq = 0; seq < 1000; ++seq) {
    char path[kPathBufferSize];
    size_t path_pos = 0;
    std::memcpy(path, directory, directory_length);
    path_pos += directory_length;
    if (path_pos > 0 && path[path_pos - 1] != '/') path[path_pos++] = '/';
    std::memcpy(path + path_pos, name, pos);
    path_pos += pos;
    if (seq > 0) {
      path[path_pos++] = '_';
      char seq_buffer[16];
      size_t seq_pos = sizeof(seq_buffer);
      int value = seq;
      do {
        seq_buffer[--seq_pos] = static_cast<char>('0' + (value % 10));
        value /= 10;
      } while (value > 0 && seq_pos > 0);
      const size_t seq_length = sizeof(seq_buffer) - seq_pos;
      std::memcpy(path + path_pos, seq_buffer + seq_pos, seq_length);
      path_pos += seq_length;
    }
    const char extension[] = ".log";
    std::memcpy(path + path_pos, extension, 4);
    path_pos += 4;
    path[path_pos] = '\0';

    fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (fd >= 0) break;
    if (errno != EEXIST) return;
  }
  if (fd < 0) return;

  WriteCString(fd, "Sardry Crash Report (Linux native)\n");
  WriteCString(fd, "Time (UTC): ");
  WriteCString(fd, display_time);
  WriteCString(fd, "\nSource: linux\n");
  WriteCString(fd, "AppInfo: ");
  WriteCString(fd, g_app_info.load(std::memory_order_acquire));
  WriteCString(fd, "\nSignal: ");
  WriteUnsigned(fd, static_cast<unsigned long long>(signal_number));
  WriteCString(fd, "\nPID: ");
  WriteUnsigned(fd, static_cast<unsigned long long>(getpid()));
  WriteCString(fd, "\nBacktrace:\n");
  void* frames[kMaxBacktraceFrames];
  const int frame_count = backtrace(frames, kMaxBacktraceFrames);
  if (frame_count > 0) {
    backtrace_symbols_fd(frames, frame_count, fd);
  }
  WriteCString(fd, "\n");
  close(fd);
}

void CrashSignalHandler(int signal_number, siginfo_t* info, void* context) {
  (void)info;
  (void)context;
  if (g_in_handler.test_and_set(std::memory_order_acquire)) {
    _exit(128 + signal_number);
  }
  if (g_enabled.load(std::memory_order_acquire)) {
    WriteCrashReport(signal_number);
  }
  // ハンドラ実行中は当該シグナルがブロックされたままなので、解除してから
  // 再送出する。SA_RESETHAND によりハンドラは既定動作に戻っている。
  sigset_t unblocked;
  sigemptyset(&unblocked);
  sigaddset(&unblocked, signal_number);
  sigprocmask(SIG_UNBLOCK, &unblocked, nullptr);
  raise(signal_number);
  _exit(128 + signal_number);
}

std::string DefaultDirectory() {
  const char* xdg_data_home = std::getenv("XDG_DATA_HOME");
  std::string base;
  if (xdg_data_home != nullptr && xdg_data_home[0] != '\0') {
    base = xdg_data_home;
  } else {
    const char* home = std::getenv("HOME");
    if (home != nullptr && home[0] != '\0') {
      base = std::string(home) + "/.local/share";
    } else {
      base = "/tmp";
    }
  }
  return base + "/" + APPLICATION_ID + "/crash_logs";
}

}  // namespace

void crash_handler_initialize() {
  const std::string directory = DefaultDirectory();
  StoreImmutableString(&g_directory, directory.c_str());
  const std::string marker = directory + "/.enabled";
  g_enabled.store(access(marker.c_str(), F_OK) == 0, std::memory_order_release);

  stack_t alt_stack;
  std::memset(&alt_stack, 0, sizeof(alt_stack));
  alt_stack.ss_sp = g_alt_stack;
  alt_stack.ss_size = sizeof(g_alt_stack);
  alt_stack.ss_flags = 0;
  sigaltstack(&alt_stack, nullptr);

  struct sigaction action;
  std::memset(&action, 0, sizeof(action));
  action.sa_sigaction = CrashSignalHandler;
  sigemptyset(&action.sa_mask);
  action.sa_flags = SA_SIGINFO | SA_RESETHAND | SA_ONSTACK;
  const int signals[] = {SIGSEGV, SIGABRT, SIGFPE, SIGILL, SIGBUS};
  for (int sig : signals) {
    sigaction(sig, &action, nullptr);
  }
}

void crash_handler_configure(bool enabled,
                             const char* directory,
                             const char* app_info) {
  std::lock_guard<std::mutex> lock(g_configure_mutex);
  if (directory != nullptr && directory[0] != '\0') {
    StoreImmutableString(&g_directory, directory);
  }
  if (app_info != nullptr) {
    StoreImmutableString(&g_app_info, app_info);
  }
  g_enabled.store(enabled, std::memory_order_release);

  const char* current_directory = g_directory.load(std::memory_order_acquire);
  if (current_directory == nullptr || current_directory[0] == '\0') return;
  const std::string dir(current_directory);
  if (enabled) {
    WriteEnabledMarker(dir);
    RotateCrashLogs(dir);
  } else {
    const std::string marker = dir + "/.enabled";
    unlink(marker.c_str());
  }
}
