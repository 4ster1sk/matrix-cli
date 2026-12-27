#include "crash_handler.h"

#include <dbghelp.h>
#include <knownfolders.h>
#include <shlobj.h>
#include <windows.h>

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <limits>
#include <mutex>
#include <string>
#include <vector>

#ifndef APPLICATION_NAME
#ifdef _DEBUG
#define APPLICATION_NAME L"Sardry Debug"
#else
#define APPLICATION_NAME L"Sardry"
#endif
#endif

namespace {

constexpr int kMaxBacktraceFrames = 64;
constexpr DWORD kMaxSymbolNameLength = 256;
constexpr int kMaxCrashLogFiles = 20;

std::atomic<bool> g_enabled{false};
std::atomic_flag g_handling = ATOMIC_FLAG_INIT;
std::atomic<const std::wstring*> g_directory{nullptr};
std::atomic<const std::wstring*> g_app_info{nullptr};
LPTOP_LEVEL_EXCEPTION_FILTER g_previous_filter = nullptr;
bool g_symbols_initialized = false;
std::mutex g_configure_mutex;

void StoreImmutableString(std::atomic<const std::wstring*>* target,
                          const std::wstring& value) {
  const std::wstring* current = target->load(std::memory_order_acquire);
  if (current != nullptr && *current == value) return;
  const std::wstring* copy = new std::wstring(value);
  target->store(copy, std::memory_order_release);
}

std::wstring DefaultDirectory() {
  std::wstring base;
  PWSTR known_folder = nullptr;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                     &known_folder)) &&
      known_folder != nullptr) {
    base = known_folder;
  }
  if (known_folder != nullptr) {
    CoTaskMemFree(known_folder);
  }
  if (base.empty()) {
    wchar_t buffer[MAX_PATH];
    const DWORD length = GetEnvironmentVariableW(
        L"APPDATA", buffer, static_cast<DWORD>(MAX_PATH));
    if (length > 0 && length < static_cast<DWORD>(MAX_PATH)) {
      base.assign(buffer, length);
    }
  }
  return base + L"\\tomadoi.com\\" + APPLICATION_NAME + L"\\crash_logs";
}

bool EnsureDirectoryExists(const std::wstring& path) {
  if (path.empty()) return false;
  const DWORD attributes = GetFileAttributesW(path.c_str());
  if (attributes != INVALID_FILE_ATTRIBUTES) {
    return (attributes & FILE_ATTRIBUTE_DIRECTORY) != 0;
  }
  if (path.size() == 2 && path[1] == L':') return true;
  const size_t separator = path.find_last_of(L"\\/");
  if (separator != std::wstring::npos && separator > 0) {
    if (!EnsureDirectoryExists(path.substr(0, separator))) return false;
  }
  if (CreateDirectoryW(path.c_str(), nullptr)) return true;
  return GetLastError() == ERROR_ALREADY_EXISTS;
}

void WriteEnabledMarker(const std::wstring& directory) {
  if (!EnsureDirectoryExists(directory)) return;
  const std::wstring marker = directory + L"\\.enabled";
  const HANDLE handle =
      CreateFileW(marker.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                  FILE_ATTRIBUTE_NORMAL, nullptr);
  if (handle == INVALID_HANDLE_VALUE) return;
  DWORD written = 0;
  WriteFile(handle, "1", 1, &written, nullptr);
  CloseHandle(handle);
}

bool IsAsciiDigit(wchar_t c) { return c >= L'0' && c <= L'9'; }

struct CrashLogEntry {
  std::wstring name;
  uint64_t timestamp;
  uint64_t sequence;
};

// crash_YYYYMMDD_HHMMSS_mmm_<lowercase source>[_<digits>].log のみを許可する。
bool ParseCrashLogName(const std::wstring& name,
                       uint64_t* timestamp,
                       uint64_t* sequence) {
  const size_t kPrefixLength = 6;
  const size_t kMinLength =
      kPrefixLength + 8 + 1 + 6 + 1 + 3 + 1 + 1 + 4;
  if (name.size() < kMinLength) return false;
  if (name.compare(0, kPrefixLength, L"crash_") != 0) return false;

  size_t pos = kPrefixLength;
  const size_t date_start = pos;
  for (size_t i = 0; i < 8; ++i) {
    if (!IsAsciiDigit(name[pos + i])) return false;
  }
  pos += 8;
  if (name[pos++] != L'_') return false;
  const size_t time_start = pos;
  for (size_t i = 0; i < 6; ++i) {
    if (!IsAsciiDigit(name[pos + i])) return false;
  }
  pos += 6;
  if (name[pos++] != L'_') return false;
  const size_t millis_start = pos;
  for (size_t i = 0; i < 3; ++i) {
    if (!IsAsciiDigit(name[pos + i])) return false;
  }
  pos += 3;
  if (name[pos++] != L'_') return false;

  const size_t source_start = pos;
  while (pos < name.size() && name[pos] >= L'a' && name[pos] <= L'z') ++pos;
  if (pos == source_start) return false;

  uint64_t seq = 0;
  if (pos < name.size() && name[pos] == L'_') {
    ++pos;
    const size_t digits_start = pos;
    while (pos < name.size() && IsAsciiDigit(name[pos])) {
      const uint64_t digit = static_cast<uint64_t>(name[pos] - L'0');
      if (seq > (std::numeric_limits<uint64_t>::max() - digit) / 10) {
        return false;
      }
      seq = seq * 10 + digit;
      ++pos;
    }
    if (pos == digits_start) return false;
  }
  if (name.size() - pos != 4) return false;
  if (name.compare(pos, 4, L".log") != 0) return false;

  uint64_t ts = 0;
  const size_t date_end = date_start + 8;
  const size_t time_end = time_start + 6;
  const size_t millis_end = millis_start + 3;
  for (size_t i = date_start; i < date_end; ++i) {
    ts = ts * 10 + static_cast<uint64_t>(name[i] - L'0');
  }
  for (size_t i = time_start; i < time_end; ++i) {
    ts = ts * 10 + static_cast<uint64_t>(name[i] - L'0');
  }
  for (size_t i = millis_start; i < millis_end; ++i) {
    ts = ts * 10 + static_cast<uint64_t>(name[i] - L'0');
  }

  *timestamp = ts;
  *sequence = seq;
  return true;
}

void RotateCrashLogs(const std::wstring& directory) {
  WIN32_FIND_DATAW data;
  const std::wstring pattern = directory + L"\\*";
  HANDLE find = FindFirstFileW(pattern.c_str(), &data);
  if (find == INVALID_HANDLE_VALUE) return;
  std::vector<CrashLogEntry> entries;
  do {
    const DWORD attributes = data.dwFileAttributes;
    if ((attributes & FILE_ATTRIBUTE_DIRECTORY) != 0) continue;
    if ((attributes & FILE_ATTRIBUTE_REPARSE_POINT) != 0) continue;
    const std::wstring name(data.cFileName);
    uint64_t timestamp = 0;
    uint64_t sequence = 0;
    if (!ParseCrashLogName(name, &timestamp, &sequence)) continue;
    entries.push_back({name, timestamp, sequence});
  } while (FindNextFileW(find, &data) != FALSE);
  FindClose(find);

  std::sort(entries.begin(), entries.end(),
            [](const CrashLogEntry& a, const CrashLogEntry& b) {
              if (a.timestamp != b.timestamp) {
                return a.timestamp < b.timestamp;
              }
              if (a.sequence != b.sequence) return a.sequence < b.sequence;
              return a.name < b.name;
            });
  if (entries.size() <= static_cast<size_t>(kMaxCrashLogFiles)) return;
  const size_t excess =
      entries.size() - static_cast<size_t>(kMaxCrashLogFiles);
  for (size_t i = 0; i < excess; ++i) {
    DeleteFileW((directory + L"\\" + entries[i].name).c_str());
  }
}

bool WriteUtf8(HANDLE handle, const std::wstring& text) {
  if (text.empty()) return true;
  const int size = WideCharToMultiByte(CP_UTF8, 0, text.c_str(),
                                       static_cast<int>(text.size()), nullptr,
                                       0, nullptr, nullptr);
  if (size <= 0) return false;
  std::string utf8(static_cast<size_t>(size), '\0');
  WideCharToMultiByte(CP_UTF8, 0, text.c_str(),
                      static_cast<int>(text.size()), utf8.data(), size, nullptr,
                      nullptr);
  DWORD written = 0;
  return WriteFile(handle, utf8.data(), static_cast<DWORD>(utf8.size()),
                   &written, nullptr) != FALSE;
}

std::wstring HexValue(DWORD64 value) {
  wchar_t buffer[32];
  _snwprintf_s(buffer, sizeof(buffer) / sizeof(wchar_t), _TRUNCATE,
              L"0x%llX", static_cast<unsigned long long>(value));
  return buffer;
}

LONG CallPreviousFilter(EXCEPTION_POINTERS* exception_pointers) {
  if (g_previous_filter != nullptr) {
    return g_previous_filter(exception_pointers);
  }
  return EXCEPTION_CONTINUE_SEARCH;
}

void WriteCrashReport(EXCEPTION_POINTERS* exception_pointers) {
  const std::wstring* directory = g_directory.load(std::memory_order_acquire);
  if (directory == nullptr || directory->empty()) return;
  WriteEnabledMarker(*directory);

  SYSTEMTIME now;
  GetSystemTime(&now);
  wchar_t stamp[32];
  _snwprintf_s(stamp, sizeof(stamp) / sizeof(wchar_t), _TRUNCATE,
               L"%04u%02u%02u_%02u%02u%02u_%03u",
             static_cast<unsigned>(now.wYear),
             static_cast<unsigned>(now.wMonth),
             static_cast<unsigned>(now.wDay),
             static_cast<unsigned>(now.wHour),
             static_cast<unsigned>(now.wMinute),
             static_cast<unsigned>(now.wSecond),
             static_cast<unsigned>(now.wMilliseconds));

  const std::wstring base_name =
      *directory + L"\\crash_" + stamp + L"_windows";
  HANDLE file = INVALID_HANDLE_VALUE;
  for (int seq = 0; seq < 1000; ++seq) {
    std::wstring candidate = base_name;
    if (seq > 0) candidate += L"_" + std::to_wstring(seq);
    candidate += L".log";
    file = CreateFileW(candidate.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
                       FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file != INVALID_HANDLE_VALUE) break;
    const DWORD error = GetLastError();
    if (error != ERROR_FILE_EXISTS && error != ERROR_ALREADY_EXISTS) return;
  }
  if (file == INVALID_HANDLE_VALUE) return;

  wchar_t time_text[64];
  _snwprintf_s(time_text, sizeof(time_text) / sizeof(wchar_t), _TRUNCATE,
               L"%04u-%02u-%02u %02u:%02u:%02u.%03u UTC",
             static_cast<unsigned>(now.wYear),
             static_cast<unsigned>(now.wMonth),
             static_cast<unsigned>(now.wDay),
             static_cast<unsigned>(now.wHour),
             static_cast<unsigned>(now.wMinute),
             static_cast<unsigned>(now.wSecond),
             static_cast<unsigned>(now.wMilliseconds));

  std::wstring report;
  report += L"Sardry Crash Report (Windows native)\n";
  report += L"Time (UTC): ";
  report += time_text;
  report += L"\nSource: windows\n";
  const std::wstring* app_info = g_app_info.load(std::memory_order_acquire);
  report += L"AppInfo: ";
  if (app_info != nullptr) report += *app_info;
  report += L"\nPID: " + std::to_wstring(GetCurrentProcessId());
  report += L"\nThread: " + std::to_wstring(GetCurrentThreadId());
  if (exception_pointers != nullptr &&
      exception_pointers->ExceptionRecord != nullptr) {
    const EXCEPTION_RECORD* record = exception_pointers->ExceptionRecord;
    report += L"\nExceptionCode: " +
              HexValue(static_cast<DWORD64>(record->ExceptionCode));
    report += L"\nExceptionAddress: " +
              HexValue(reinterpret_cast<DWORD64>(record->ExceptionAddress));
  }
  report += L"\nBacktrace:\n";
  WriteUtf8(file, report);

  if (exception_pointers != nullptr &&
      exception_pointers->ContextRecord != nullptr) {
    const HANDLE process = GetCurrentProcess();
    const HANDLE thread = GetCurrentThread();
    const bool symbols_initialized = g_symbols_initialized;

    CONTEXT context = *exception_pointers->ContextRecord;
    STACKFRAME64 frame;
    std::memset(&frame, 0, sizeof(frame));
#if defined(_M_AMD64)
    const DWORD machine_type = IMAGE_FILE_MACHINE_AMD64;
    frame.AddrPC.Offset = context.Rip;
    frame.AddrFrame.Offset = context.Rbp;
    frame.AddrStack.Offset = context.Rsp;
#elif defined(_M_ARM64)
    const DWORD machine_type = IMAGE_FILE_MACHINE_ARM64;
    frame.AddrPC.Offset = context.Pc;
    frame.AddrFrame.Offset = context.Fp;
    frame.AddrStack.Offset = context.Sp;
#elif defined(_M_IX86)
    const DWORD machine_type = IMAGE_FILE_MACHINE_I386;
    frame.AddrPC.Offset = context.Eip;
    frame.AddrFrame.Offset = context.Ebp;
    frame.AddrStack.Offset = context.Esp;
#else
#error "Unsupported Windows architecture"
#endif
    frame.AddrPC.Mode = AddrModeFlat;
    frame.AddrFrame.Mode = AddrModeFlat;
    frame.AddrStack.Mode = AddrModeFlat;

    for (int index = 0; index < kMaxBacktraceFrames; ++index) {
      if (!StackWalk64(machine_type, process, thread, &frame, &context, nullptr,
                       SymFunctionTableAccess64, SymGetModuleBase64, nullptr)) {
        break;
      }
      if (frame.AddrPC.Offset == 0) break;

      std::wstring line = L"  #" + std::to_wstring(index) + L" ";
      DWORD64 module_base = 0;
      IMAGEHLP_MODULEW64 module_info;
      std::memset(&module_info, 0, sizeof(module_info));
      module_info.SizeOfStruct =
          static_cast<DWORD>(sizeof(module_info));
      if (symbols_initialized &&
          SymGetModuleInfoW64(process, frame.AddrPC.Offset, &module_info)) {
        module_base = module_info.BaseOfDll;
        line += module_info.ModuleName;
      } else {
        line += L"<module>";
      }
      line += L"+" + HexValue(frame.AddrPC.Offset - module_base);

      if (symbols_initialized) {
        alignas(16) BYTE symbol_buffer[sizeof(SYMBOL_INFOW) +
                                        kMaxSymbolNameLength * sizeof(wchar_t)];
        SYMBOL_INFOW* symbol = reinterpret_cast<SYMBOL_INFOW*>(symbol_buffer);
        std::memset(symbol_buffer, 0, sizeof(symbol_buffer));
        symbol->SizeOfStruct = static_cast<DWORD>(sizeof(SYMBOL_INFOW));
        symbol->MaxNameLen = kMaxSymbolNameLength;
        DWORD64 displacement = 0;
        if (SymFromAddrW(process, frame.AddrPC.Offset, &displacement, symbol)) {
          line += L" ";
          line += symbol->Name;
          line += L"+" + HexValue(displacement);
        }
        IMAGEHLP_LINEW64 source_line;
        std::memset(&source_line, 0, sizeof(source_line));
        source_line.SizeOfStruct = static_cast<DWORD>(sizeof(source_line));
        DWORD line_displacement = 0;
        if (SymGetLineFromAddrW64(process, frame.AddrPC.Offset,
                                  &line_displacement, &source_line)) {
          line += L" (";
          line += source_line.FileName;
          line += L":" + std::to_wstring(source_line.LineNumber) + L")";
        }
      }
      line += L"\n";
      WriteUtf8(file, line);
    }
  }

  CloseHandle(file);
  RotateCrashLogs(*directory);
}

LONG WINAPI CrashExceptionFilter(EXCEPTION_POINTERS* exception_pointers) {
  if (!g_enabled.load(std::memory_order_acquire)) {
    return CallPreviousFilter(exception_pointers);
  }
  if (g_handling.test_and_set(std::memory_order_acquire)) {
    return CallPreviousFilter(exception_pointers);
  }
  WriteCrashReport(exception_pointers);
  const LONG result = CallPreviousFilter(exception_pointers);
  if (result == EXCEPTION_CONTINUE_EXECUTION) {
    g_handling.clear(std::memory_order_release);
  }
  return result;
}

}  // namespace

void crash_handler_initialize() {
  const std::wstring directory = DefaultDirectory();
  StoreImmutableString(&g_directory, directory);
  const std::wstring marker = directory + L"\\.enabled";
  g_enabled.store(GetFileAttributesW(marker.c_str()) != INVALID_FILE_ATTRIBUTES,
                  std::memory_order_release);
  SymSetOptions(SYMOPT_UNDNAME | SYMOPT_DEFERRED_LOADS | SYMOPT_LOAD_LINES);
  g_symbols_initialized =
      SymInitialize(GetCurrentProcess(), nullptr, TRUE) != FALSE;
  g_previous_filter = SetUnhandledExceptionFilter(CrashExceptionFilter);
}

void crash_handler_shutdown() {
  std::lock_guard<std::mutex> lock(g_configure_mutex);
  if (g_symbols_initialized) {
    SymCleanup(GetCurrentProcess());
    g_symbols_initialized = false;
  }
  SetUnhandledExceptionFilter(g_previous_filter);
  g_previous_filter = nullptr;
}

void crash_handler_configure(bool enabled,
                             const std::wstring& directory,
                             const std::wstring& app_info) {
  std::lock_guard<std::mutex> lock(g_configure_mutex);
  if (!directory.empty()) {
    StoreImmutableString(&g_directory, directory);
  }
  if (!app_info.empty()) {
    StoreImmutableString(&g_app_info, app_info);
  }
  g_enabled.store(enabled, std::memory_order_release);
  const std::wstring* current =
      g_directory.load(std::memory_order_acquire);
  if (current == nullptr || current->empty()) return;
  if (enabled) {
    WriteEnabledMarker(*current);
    RotateCrashLogs(*current);
  } else {
    DeleteFileW((*current + L"\\.enabled").c_str());
  }
}
