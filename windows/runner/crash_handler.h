#ifndef RUNNER_CRASH_HANDLER_H_
#define RUNNER_CRASH_HANDLER_H_

#include <string>

// クラッシュハンドラを初期化し、未処理例外フィルタを登録する。
// 初期有効状態は保存先の .enabled マーカーで決まる。
void crash_handler_initialize();

// シンボルハンドルと例外フィルタを解放する。
void crash_handler_shutdown();

// Dart 側の設定を反映する。
void crash_handler_configure(bool enabled,
                             const std::wstring& directory,
                             const std::wstring& app_info);

#endif  // RUNNER_CRASH_HANDLER_H_
