// 音声バックエンドの有無の確認。
//
// Linux の WebRTC は音声デバイス（PulseAudio / PipeWire の pulse 互換 / ALSA）を初期化できないと
// プロセスごと abort する（adm_helpers.cc "Failed to initialize the ADM"）。
// サウンドサーバーもサウンドカードもない環境（ヘッドレス・コンテナ）では WebRTC を呼ばない。

import 'dart:io';

bool? _cached;

/// 音声デバイスを使えそうか。Linux 以外は常に true。
bool get audioBackendAvailable => _cached ??= _probe();

bool _probe() {
  if (!Platform.isLinux) return true;
  final env = Platform.environment;
  if ((env['PULSE_SERVER'] ?? '').isNotEmpty) return true;
  final runtime = env['XDG_RUNTIME_DIR'] ?? '/run/user/${_uid()}';
  for (final p in ['$runtime/pulse/native', '$runtime/pipewire-0']) {
    if (FileSystemEntity.typeSync(p) != FileSystemEntityType.notFound) {
      return true;
    }
  }
  // サウンドサーバーなしで ALSA を直接使う場合
  try {
    final cards = File('/proc/asound/cards').readAsStringSync();
    return !cards.contains('no soundcards') && cards.trim().isNotEmpty;
  } on FileSystemException {
    return false;
  }
}

String _uid() {
  try {
    final status = File('/proc/self/status').readAsLinesSync();
    final line = status.firstWhere(
      (l) => l.startsWith('Uid:'),
      orElse: () => '',
    );
    return line.split(RegExp(r'\s+')).elementAtOrNull(1) ?? '1000';
  } on FileSystemException {
    return '1000';
  }
}

/// 音声デバイスがないときのエラー。
class NoAudioBackendException implements Exception {
  const NoAudioBackendException();

  @override
  String toString() => '音声デバイスが見つかりません（PulseAudio / PipeWire またはサウンドカードが必要です）';
}
