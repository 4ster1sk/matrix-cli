// 音声設定（入出力デバイス・VAD 入力感度・プッシュトゥトーク・WebRTC の音声処理）。

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';
import '../audio_backend.dart';
import '../audio_settings.dart';
import '../mic_test_recorder.dart';
import '../ptt_service.dart';
import '../voice_controller.dart';
import '../voice_models.dart';
import '../voice_providers.dart';

Future<void> openVoiceSettings(BuildContext context) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: MvColors.base,
          appBar: AppBar(title: const Text('音声設定'), backgroundColor: MvColors.base),
          body: const VoiceSettingsPage(),
        ),
      ),
    );

/// 入力レベルメーターの範囲（dBFS）。
const _minDb = -80.0;
const _maxDb = 0.0;

class VoiceSettingsPage extends ConsumerStatefulWidget {
  const VoiceSettingsPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  ConsumerState<VoiceSettingsPage> createState() => _VoiceSettingsPageState();
}

class _VoiceSettingsPageState extends ConsumerState<VoiceSettingsPage> {
  List<VoiceAudioDevice> _devices = const [];
  StreamSubscription<void>? _devSub;
  late final VoiceController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(voiceControllerProvider);
    unawaited(_loadDevices());
    _devSub = _controller.audioDevicesChanged.listen((_) => unawaited(_loadDevices()));
    // 設定画面を開いている間はマイクのレベルを測る（通話中でなくても使える）。
    unawaited(_controller.startMicTest());
  }

  @override
  void dispose() {
    unawaited(_devSub?.cancel());
    unawaited(_controller.stopMicTest());
    super.dispose();
  }

  Future<void> _loadDevices() async {
    final list = await _controller.listAudioDevices();
    if (mounted) setState(() => _devices = list);
  }

  Future<void> _update(AudioSettings Function(AudioSettings) f) =>
      ref.read(audioSettingsProvider.notifier).change(f);

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(audioSettingsProvider).value ?? const AudioSettings();
    final inputs = _devices.where((d) => d.isInput).toList();
    final outputs = _devices.where((d) => !d.isInput).toList();
    final wide = MediaQuery.sizeOf(context).width >= 700;

    Widget deviceBox(String title, List<VoiceAudioDevice> list, String? value,
            ValueChanged<String?> onChanged) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: MvText.dim),
          const SizedBox(height: 6),
          DropdownButtonFormField<String?>(
            initialValue: list.any((d) => d.id == value) ? value : null,
            isExpanded: true,
            dropdownColor: MvColors.cardRaised,
            items: [
              const DropdownMenuItem(value: null, child: Text('既定のデバイス')),
              for (final d in list)
                DropdownMenuItem(value: d.id, child: Text(d.label, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: onChanged,
          ),
        ]);

    final inDev = deviceBox('入力デバイス（マイク）', inputs, settings.inputDeviceId,
        (v) => unawaited(_update((s) => s.copyWith(inputDeviceId: v, clearInputDevice: v == null))));
    final outDev = deviceBox('出力デバイス（スピーカー）', outputs, settings.outputDeviceId,
        (v) => unawaited(_update((s) => s.copyWith(outputDeviceId: v, clearOutputDevice: v == null))));

    final body = ListView(padding: const EdgeInsets.all(24), children: [
      const Text('音声設定', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      const SizedBox(height: 2),
      const Text('入出力デバイス ・ マイクテスト ・ VAD / Push-to-Talk ・ WebRTC 音声処理', style: MvText.dim),
      const SizedBox(height: 20),
      if (!audioBackendAvailable) ...[
        MvCard(
          shadow: false,
          color: MvColors.cardRaised,
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            const Icon(Icons.warning_amber_rounded, color: MvColors.warning, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(const NoAudioBackendException().toString(), style: const TextStyle(fontSize: 12.5))),
          ]),
        ),
        const SizedBox(height: 16),
      ],
      if (wide)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: inDev),
          const SizedBox(width: 16),
          Expanded(child: outDev),
        ])
      else ...[inDev, const SizedBox(height: 14), outDev],
      const SizedBox(height: 22),
      const Text('入力モード', style: MvText.dim),
      const SizedBox(height: 6),
      _ModeSwitch(
        value: settings.inputMode,
        onChanged: (m) => unawaited(_update((s) => s.copyWith(inputMode: m))),
      ),
      if (settings.inputMode == VoiceInputMode.pushToTalk) ...[
        const SizedBox(height: 14),
        _PttKeyBox(
          keyName: settings.pttKey,
          onChanged: (k) => unawaited(_update((s) => s.copyWith(pttKey: k))),
        ),
      ],
      const SizedBox(height: 16),
      _MicTestCard(
        controller: _controller,
        settings: settings,
        onThresholdChanged: (v) => unawaited(_update((s) => s.copyWith(vadThresholdDb: v))),
      ),
      const SizedBox(height: 24),
      const Text('WebRTC 音声処理（録音時の設定がそのまま反映されます）', style: MvText.dim),
      const SizedBox(height: 8),
      LayoutBuilder(builder: (context, c) {
        final cards = [
          _ToggleCard(
            title: 'ノイズ抑制',
            sub: 'WebRTC NS',
            value: settings.noiseSuppression,
            onChanged: (v) => unawaited(_update((s) => s.copyWith(noiseSuppression: v))),
          ),
          _ToggleCard(
            title: 'エコー抑制',
            sub: 'WebRTC AEC',
            value: settings.echoCancellation,
            onChanged: (v) => unawaited(_update((s) => s.copyWith(echoCancellation: v))),
          ),
          _ToggleCard(
            title: '自動ゲイン',
            sub: 'WebRTC AGC',
            value: settings.autoGainControl,
            onChanged: (v) => unawaited(_update((s) => s.copyWith(autoGainControl: v))),
          ),
        ];
        if (c.maxWidth < 520) {
          return Column(children: [for (final w in cards) Padding(padding: const EdgeInsets.only(bottom: 10), child: w)]);
        }
        return Row(children: [
          for (final (i, w) in cards.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: w),
          ],
        ]);
      }),
    ]);
    return widget.embedded ? body : Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: body));
  }
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.value, required this.onChanged});
  final VoiceInputMode value;
  final ValueChanged<VoiceInputMode> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(VoiceInputMode m, String label) {
      final on = m == value;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(m),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              gradient: on ? MvColors.accentGradient : null,
              borderRadius: MvRadius.brPill,
            ),
            alignment: Alignment.center,
            child: Text('${on ? '●' : '○'} $label',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: on ? MvColors.onAccent : MvColors.textMuted,
                )),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: MvColors.input,
        borderRadius: MvRadius.brPill,
        border: Border.all(color: MvColors.border),
      ),
      child: Row(children: [
        seg(VoiceInputMode.vad, '音声検出 (VAD)'),
        seg(VoiceInputMode.pushToTalk, 'プッシュトゥトーク (PTT)'),
      ]),
    );
  }
}

/// マイクテスト（10秒録音 → 再生）とリアルタイム入力レベルメーター。
class _MicTestCard extends StatelessWidget {
  const _MicTestCard({
    required this.controller,
    required this.settings,
    required this.onThresholdChanged,
  });

  final VoiceController controller;
  final AudioSettings settings;
  final ValueChanged<double> onThresholdChanged;

  static String _fmtSec(int ms, {bool ceil = false}) {
    final raw = ceil ? (ms / 1000).ceil() : (ms / 1000).floor();
    final totalSec = raw.clamp(0, 599);
    final m = totalSec ~/ 60;
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isVad = settings.inputMode == VoiceInputMode.vad;
    return StreamBuilder<MicTestState>(
      initialData: controller.micTestState,
      stream: controller.micTestStateStream,
      builder: (context, testSnap) {
        final test = testSnap.data ?? const MicTestState();
        final cardColor = test.isRecording
            ? Color.lerp(MvColors.cardRaised, MvColors.dangerSurface, 0.45)!
            : test.isPlaying
                ? Color.lerp(MvColors.cardRaised, MvColors.accentSurface, 0.45)!
                : MvColors.cardRaised;
        final borderColor = test.isRecording
            ? MvColors.danger
            : test.isPlaying
                ? MvColors.accent
                : MvColors.border;

        return StreamBuilder<double>(
          stream: controller.inputLevelDb,
          builder: (context, levelSnap) {
            final db = levelSnap.data;
            final gateOpen = isVad && db != null && db >= settings.vadThresholdDb;
            final currentDbLabel = db == null ? '-- dB' : '${db.round()} dB';

            return MvCard(
              shadow: false,
              color: cardColor,
              borderColor: borderColor,
              radius: MvRadius.brXl,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          const Text('マイクテスト ・ 入力レベル', style: MvText.section),
                          if (test.isRecording)
                            MvTag(
                              '録音中 ${_fmtSec(test.elapsedMs)} / ${_fmtSec(test.maxDurationMs, ceil: true)}',
                              icon: Icons.fiber_manual_record,
                              color: MvColors.danger,
                              mono: true,
                            )
                          else if (test.isPlaying)
                            MvTag(
                              '再生中 ${_fmtSec(test.elapsedMs)} / ${_fmtSec(test.recordedMs, ceil: true)}',
                              icon: Icons.play_arrow,
                              color: MvColors.accentBright,
                              mono: true,
                            ),
                          if (isVad)
                            MvTag(
                              gateOpen ? '● 送信中' : '○ 待機中',
                              color: gateOpen ? MvColors.accentBright : MvColors.textMuted,
                            ),
                        ],
                      ),
                      _TestActions(controller: controller, test: test),
                    ],
                  ),
                  if (test.isRecording || test.isPlaying) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: MvRadius.brPill,
                      child: LinearProgressIndicator(
                        value: test.progress,
                        minHeight: 6,
                        backgroundColor: MvColors.input,
                        color: test.isRecording ? MvColors.danger : MvColors.accentBright,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (isVad)
                        const Text.rich(TextSpan(children: [
                          TextSpan(text: '入力感度（', style: MvText.dim),
                          TextSpan(text: 'VAD ゲートしきい値', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                          TextSpan(text: ' / ヒステリシス 300ms）', style: MvText.dim),
                        ]))
                      else
                        const Text('リアルタイム入力レベル（PTT モードでもマイク反応を確認できます）', style: MvText.dim),
                      Text(
                        isVad
                            ? '現在 $currentDbLabel / しきい値 ${settings.vadThresholdDb.round()} dB'
                            : '現在 $currentDbLabel',
                        style: MvText.code,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _VadMeter(
                    levelDb: db,
                    threshold: settings.vadThresholdDb,
                    showThreshold: isVad,
                    onChanged: onThresholdChanged,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final tick in const ['-80 dB', '-60 dB', '-40 dB', '-20 dB', '0 dB'])
                        Text(tick, style: MvText.handle),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (test.error != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: MvColors.dangerSurface,
                        borderRadius: MvRadius.brMd,
                        border: Border.all(color: MvColors.danger.withValues(alpha: 0.6)),
                      ),
                      child: Text(test.error!, style: const TextStyle(fontSize: 11.5, color: MvColors.text)),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: MvColors.card,
                        borderRadius: MvRadius.brMd,
                        border: Border.all(color: MvColors.border),
                      ),
                      child: Text(
                        test.isRecording
                            ? 'そのままマイクに向かって話してください。10 秒経つと自動で再生が始まります（途中で「停止して再生」も押せます）。'
                            : test.isPlaying
                                ? '録音した音声を再生しています。終了後も「もう一度再生」で確認できます。'
                                : '「10秒録音テスト」を押すと最大 10 秒間録音したあと自動で再生します（通話中は他参加者への送信を一時停止）。',
                        style: const TextStyle(fontSize: 11.5, color: MvColors.textSoft),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _TestActions extends StatelessWidget {
  const _TestActions({required this.controller, required this.test});

  final VoiceController controller;
  final MicTestState test;

  @override
  Widget build(BuildContext context) {
    final enabled = audioBackendAvailable;
    const compactPad = EdgeInsets.symmetric(horizontal: 14, vertical: 8);

    if (test.isRecording) {
      return OutlinedButton.icon(
        onPressed: enabled ? () => unawaited(controller.stopMicTestRecordingAndPlay()) : null,
        style: OutlinedButton.styleFrom(
          backgroundColor: MvColors.dangerSurface,
          foregroundColor: MvColors.danger,
          side: const BorderSide(color: MvColors.danger),
          padding: compactPad,
        ),
        icon: const Icon(Icons.stop_rounded, size: 16),
        label: const Text('停止して再生', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      );
    }

    if (test.isPlaying) {
      return Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          OutlinedButton(
            onPressed: enabled ? () => unawaited(controller.startMicTestRecording()) : null,
            style: OutlinedButton.styleFrom(padding: compactPad),
            child: const Text('録音し直す', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          OutlinedButton.icon(
            onPressed: enabled ? () => unawaited(controller.stopMicTestPlayback()) : null,
            style: OutlinedButton.styleFrom(
              backgroundColor: MvColors.dangerSurface,
              foregroundColor: MvColors.danger,
              side: const BorderSide(color: MvColors.danger),
              padding: compactPad,
            ),
            icon: const Icon(Icons.stop_rounded, size: 16),
            label: const Text('再生を停止', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        if (test.hasRecording)
          OutlinedButton.icon(
            onPressed: enabled ? () => unawaited(controller.replayMicTest()) : null,
            style: OutlinedButton.styleFrom(padding: compactPad),
            icon: const Icon(Icons.play_arrow_rounded, size: 16),
            label: const Text('もう一度再生', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        FilledButton.icon(
          onPressed: enabled ? () => unawaited(controller.startMicTestRecording()) : null,
          style: FilledButton.styleFrom(padding: compactPad),
          icon: const Icon(Icons.fiber_manual_record, size: 14),
          label: const Text('10秒録音テスト', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

/// 入力レベル（グラデーション）としきい値つまみ。
class _VadMeter extends StatelessWidget {
  const _VadMeter({
    required this.levelDb,
    required this.threshold,
    required this.showThreshold,
    required this.onChanged,
  });

  final double? levelDb;
  final double threshold;
  final bool showThreshold;
  final ValueChanged<double> onChanged;

  double _frac(double db) => ((db - _minDb) / (_maxDb - _minDb)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      if (w <= 0) return const SizedBox.shrink();
      void set(double dx) => onChanged((_minDb + (dx / w).clamp(0, 1) * (_maxDb - _minDb)).roundToDouble());
      final lv = _frac(levelDb ?? _minDb);
      final th = _frac(threshold);
      final maxHandleLeft = w > 22 ? w - 22 : 0.0;
      final meter = SizedBox(
        height: showThreshold ? 26 : 16,
        child: Stack(alignment: Alignment.centerLeft, clipBehavior: Clip.none, children: [
          Container(
            height: 12,
            decoration: const BoxDecoration(color: MvColors.input, borderRadius: MvRadius.brPill),
          ),
          ClipRRect(
            borderRadius: MvRadius.brPill,
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: lv,
              child: Container(
                width: w,
                height: 12,
                decoration: const BoxDecoration(gradient: MvColors.meterGradient),
              ),
            ),
          ),
          if (showThreshold) ...[
            // しきい値より下は暗くする。
            Positioned(
              left: 0,
              width: w * th,
              child: Container(
                height: 12,
                decoration: BoxDecoration(
                  color: MvColors.background.withValues(alpha: 0.55),
                  borderRadius: const BorderRadius.horizontal(left: MvRadius.pill),
                ),
              ),
            ),
            Positioned(
              left: (w * th - 11).clamp(0.0, maxHandleLeft),
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: MvColors.accentBright, width: 3),
                ),
              ),
            ),
          ],
        ]),
      );
      if (!showThreshold) return meter;
      return GestureDetector(
        onTapDown: (d) => set(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => set(d.localPosition.dx),
        child: meter,
      );
    });
  }
}

class _PttKeyBox extends StatefulWidget {
  const _PttKeyBox({required this.keyName, required this.onChanged});
  final String keyName;
  final ValueChanged<String> onChanged;

  @override
  State<_PttKeyBox> createState() => _PttKeyBoxState();
}

class _PttKeyBoxState extends State<_PttKeyBox> {
  bool _recording = false;
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = Platform.isAndroid
        ? '※ Android では通話画面の PTT ボタンを使います'
        : isWayland
            ? '※ Wayland ではアプリにフォーカスがあるときのみ動作します'
            : '※ 他のアプリを使っていても動作します（グローバルホットキー）';
    return MvCard(
      shadow: false,
      color: MvColors.cardRaised,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Focus(
        focusNode: _focus,
        onKeyEvent: (node, e) {
          if (!_recording || e is! KeyDownEvent) return KeyEventResult.ignored;
          widget.onChanged(PttKeys.nameOf(e.physicalKey));
          setState(() => _recording = false);
          return KeyEventResult.handled;
        },
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
          const Text('PTT ショートカット', style: TextStyle(fontSize: 13)),
          InkWell(
            borderRadius: MvRadius.brPill,
            onTap: () {
              setState(() => _recording = true);
              _focus.requestFocus();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(
                color: MvColors.accentSurface,
                borderRadius: MvRadius.brPill,
                border: Border.all(color: _recording ? MvColors.warning : MvColors.accentBright),
              ),
              child: Text(_recording ? 'キーを押してください…' : PttKeys.label(widget.keyName),
                  style: MvText.code.copyWith(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          ),
          Text(note, style: const TextStyle(fontSize: 11, color: MvColors.warning)),
        ]),
      ),
    );
  }
}

class _ToggleCard extends StatelessWidget {
  const _ToggleCard({required this.title, required this.sub, required this.value, required this.onChanged});
  final String title;
  final String sub;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MvCard(
        shadow: false,
        color: MvColors.cardRaised,
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 13)),
              Text(sub, style: MvText.handle),
            ]),
          ),
          Switch(value: value, onChanged: onChanged),
        ]),
      );
}
