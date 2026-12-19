// ローカルトラックと LiveKit ルームの解放ユーティリティ。

import 'package:livekit_client/livekit_client.dart' as lk;

/// [track] を止めて解放する（ローカルカメラ・画面共有の共通処理）。
Future<void> disposeLocalTrack(lk.LocalTrack? track) async {
  if (track == null) return;
  try {
    await track.stop();
  } on Object {
    // 既に止まっている。
  }
  try {
    await track.dispose();
  } on Object {
    // 破棄済み。
  }
}

/// [keepVideo] と共有している `MediaStream` を壊さずに [track] だけを止める。
///
/// `createScreenShareTracksWithAudio` が返す映像・音声は同一の `MediaStream` に属し、
/// `LocalTrack.stop()` は `mediaStream.dispose()` まで呼ぶ。映像を継続したい経路では
/// 共有ストリームを破棄せず `mediaStreamTrack.stop()` だけを呼ぶ。
Future<void> stopTrackKeepingSharedStream(
  lk.LocalTrack track, {
  required lk.LocalVideoTrack keepVideo,
}) async {
  var sharesStream = true;
  try {
    final trackStream = track.mediaStream;
    final videoStream = keepVideo.mediaStream;
    sharesStream =
        identical(trackStream, videoStream) || trackStream.id == videoStream.id;
  } on Object {
    // モック等で mediaStream が未設定の場合は安全側（共有扱い）に倒す。
    sharesStream = true;
  }
  if (!sharesStream) {
    await disposeLocalTrack(track);
    return;
  }
  try {
    await track.mediaStreamTrack.stop();
  } on Object {
    // 既に止まっている。
  }
}

/// LiveKit のイベントリスナーとルームを順に破棄する。
Future<void> disposeLivekitPair(
  lk.EventsListener<lk.RoomEvent>? listener,
  lk.Room? lkRoom,
) async {
  try {
    await listener?.dispose();
  } on Object {
    // 破棄済み。
  }
  try {
    await lkRoom?.disconnect();
  } on Object {
    // 既に切断されている。
  }
  try {
    await lkRoom?.dispose();
  } on Object {
    // 破棄済み。
  }
}
