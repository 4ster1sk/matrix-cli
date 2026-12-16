// 音声設定（入出力デバイス・VAD 入力感度・プッシュトゥトーク・ノイズ抑制・入力ゲイン）。

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';
import '../../../platform/android_call_service.dart';
import '../audio_backend.dart';
import '../audio_settings.dart';
import '../ptt_service.dart';
import '../voice_controller.dart';
import '../voice_error_format.dart';
import '../voice_models.dart';
import '../voice_providers.dart';
import 'voice_settings_widgets.dart';

Future<void> openVoiceSettings(BuildContext context) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          backgroundColor: context.mvColors.base,
          appBar: AppBar(
            title: Text(context.l10n.voiceSettings),
            backgroundColor: context.mvColors.base,
          ),
          // AppBar があるため上は詰めず、ナビゲーションバー分の下余白だけ確保する。
          body: const SafeArea(top: false, child: VoiceSettingsPage()),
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

class _VoiceSettingsPageState extends ConsumerState<VoiceSettingsPage>
    with WidgetsBindingObserver {
  List<VoiceAudioDevice> _devices = const [];
  StreamSubscription<void>? _devSub;
  late final VoiceController _controller;

  /// バッテリー最適化の除外状態（Android のみ。読み込み中は null）。
  bool? _ignoringBatteryOptimizations;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(voiceControllerProvider);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadDevices());
    _devSub = _controller.audioDevicesChanged.listen(
      (_) => unawaited(_loadDevices()),
    );
    // 設定画面を開いている間はマイクのレベルを測る（通話中でなくても使える）。
    unawaited(_controller.startMicTest());
    if (Platform.isAndroid) unawaited(_loadBatteryOptimizations());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_devSub?.cancel());
    unawaited(_controller.stopMicTest());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // OS の設定画面から戻ったときに除外状態を読み直す。
    if (state == AppLifecycleState.resumed && Platform.isAndroid) {
      unawaited(_loadBatteryOptimizations());
    }
  }

  Future<void> _loadBatteryOptimizations() async {
    final ignoring = await AndroidCallService.isIgnoringBatteryOptimizations();
    if (mounted) setState(() => _ignoringBatteryOptimizations = ignoring);
  }

  Future<void> _openBatteryOptimizationSettings() async {
    final ignoring = await AndroidCallService.openBatteryOptimizationSettings();
    if (ignoring != null && mounted) {
      setState(() => _ignoringBatteryOptimizations = ignoring);
    }
  }

  Future<void> _loadDevices() async {
    final list = await _controller.listAudioDevices();
    if (mounted) setState(() => _devices = list);
  }

  Future<void> _update(
    AudioSettings Function(AudioSettings) f, {
    bool persist = true,
  }) => ref.read(audioSettingsProvider.notifier).change(f, persist: persist);

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(audioSettingsProvider).value ?? const AudioSettings();
    final inputs = _devices.where((d) => d.isInput).toList();
    final outputs = _devices.where((d) => !d.isInput).toList();
    final wide = MediaQuery.sizeOf(context).width >= 700;

    Widget deviceBox(
      String title,
      List<VoiceAudioDevice> list,
      String? value,
      ValueChanged<String?> onChanged,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: context.mvText.dim),
        const SizedBox(height: 6),
        DropdownButtonFormField<String?>(
          initialValue: list.any((d) => d.id == value) ? value : null,
          isExpanded: true,
          dropdownColor: context.mvColors.cardRaised,
          items: [
            DropdownMenuItem(
              value: null,
              child: Text(context.l10n.voiceDefaultDevice),
            ),
            for (final d in list)
              DropdownMenuItem(
                value: d.id,
                child: Text(d.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onChanged,
        ),
      ],
    );

    final inDev = deviceBox(
      context.l10n.voiceInputDevice,
      inputs,
      settings.inputDeviceId,
      (v) => unawaited(
        _update(
          (s) => s.copyWith(inputDeviceId: v, clearInputDevice: v == null),
        ),
      ),
    );
    final outDev = deviceBox(
      context.l10n.voiceOutputDevice,
      outputs,
      settings.outputDeviceId,
      (v) => unawaited(
        _update(
          (s) => s.copyWith(outputDeviceId: v, clearOutputDevice: v == null),
        ),
      ),
    );

    final body = ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          context.l10n.voiceSettings,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(context.l10n.voiceSettingsDescription, style: context.mvText.dim),
        const SizedBox(height: 20),
        if (!audioBackendAvailable) ...[
          MvCard(
            shadow: false,
            color: context.mvColors.cardRaised,
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: context.mvColors.warning,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    formatVoiceError(
                      const NoAudioBackendException(),
                      context.l10n,
                    ),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: inDev),
              const SizedBox(width: 16),
              Expanded(child: outDev),
            ],
          )
        else ...[
          inDev,
          const SizedBox(height: 14),
          outDev,
        ],
        const SizedBox(height: 22),
        Text(context.l10n.voiceInputMode, style: context.mvText.dim),
        const SizedBox(height: 6),
        _ModeSwitch(
          value: settings.inputMode,
          onChanged: (m) => unawaited(_update((s) => s.copyWith(inputMode: m))),
        ),
        const SizedBox(height: 22),
        if (settings.inputMode == VoiceInputMode.vad) ...[
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: context.l10n.voiceInputSensitivityPrefix,
                        style: context.mvText.dim,
                      ),
                      TextSpan(
                        text: context.l10n.voiceVadThresholdLabel,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: context.l10n.voiceInputSensitivitySuffix,
                        style: context.mvText.dim,
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                '${settings.vadThresholdDb.round()} dB',
                style: context.mvText.code,
              ),
            ],
          ),
          const SizedBox(height: 8),
          _VadMeter(
            level: _controller.inputLevelDb,
            threshold: settings.vadThresholdDb,
            onChanged: (v) =>
                unawaited(_update((s) => s.copyWith(vadThresholdDb: v))),
          ),
          const SizedBox(height: 4),
          Text(context.l10n.voiceVadBelowThreshold, style: context.mvText.dim),
        ] else
          _PttKeyBox(
            keyName: settings.pttKey,
            onChanged: (k) => unawaited(_update((s) => s.copyWith(pttKey: k))),
          ),
        const SizedBox(height: 24),
        Text(context.l10n.voiceNoiseSuppression, style: context.mvText.dim),
        const SizedBox(height: 6),
        _NoiseSuppressionSwitch(
          value: settings.noiseSuppressionMode,
          rnnoiseEnabled: rnnoiseSupported,
          onChanged: (m) =>
              unawaited(_update((s) => s.copyWith(noiseSuppressionMode: m))),
        ),
        if (settings.noiseSuppressionMode == NoiseSuppressionMode.rnnoise &&
            rnnoiseSupported) ...[
          const SizedBox(height: 6),
          Text(
            rnnoiseDisablesAec
                ? context.l10n.voiceRnnoiseNote
                : context.l10n.voiceRnnoiseWithAecNote,
            style: TextStyle(
              fontSize: 11,
              color: rnnoiseDisablesAec
                  ? context.mvColors.warning
                  : context.mvColors.textDim,
            ),
          ),
        ],
        const SizedBox(height: 16),
        _InputGainCard(
          gainDb: settings.inputGainDb,
          enabled: rnnoiseSupported,
          liveUpdate:
              !rnnoiseDisablesAec ||
              settings.noiseSuppressionMode == NoiseSuppressionMode.rnnoise,
          onChanged: (v) => unawaited(
            _update((s) => s.copyWith(inputGainDb: v), persist: false),
          ),
          onChangeEnd: (v) =>
              unawaited(_update((s) => s.copyWith(inputGainDb: v))),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            final customCapturerActive =
                rnnoiseDisablesAec &&
                (settings.noiseSuppressionMode ==
                        NoiseSuppressionMode.rnnoise ||
                    settings.inputGainDb.abs() > 0.05);
            final cards = [
              VoiceSettingsToggleCard(
                title: context.l10n.voiceEchoCancellation,
                sub: customCapturerActive
                    ? context.l10n.voiceRnnoiseGainDisablesAec
                    : context.l10n.voiceWebrtcAec,
                value: customCapturerActive ? false : settings.echoCancellation,
                onChanged: customCapturerActive
                    ? null
                    : (v) => unawaited(
                        _update((s) => s.copyWith(echoCancellation: v)),
                      ),
              ),
              VoiceSettingsToggleCard(
                title: context.l10n.voiceAutoGain,
                sub: context.l10n.voiceWebrtcAgc,
                value: settings.autoGainControl,
                onChanged: (v) =>
                    unawaited(_update((s) => s.copyWith(autoGainControl: v))),
              ),
            ];
            if (c.maxWidth < 520) {
              return Column(
                children: [
                  for (final w in cards)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: w,
                    ),
                ],
              );
            }
            return Row(
              children: [
                for (final (i, w) in cards.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(child: w),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        KeyedSubtree(
          key: const Key('voiceSettings.defaultRemoteNoiseSuppression'),
          child: VoiceSettingsToggleCard(
            title: context.l10n.voiceOtherUsersNoiseDefault,
            sub: context.l10n.voiceOtherUsersNoiseDefaultSub,
            value: settings.defaultRemoteNoiseSuppression,
            onChanged: (v) => unawaited(
              _update((s) => s.copyWith(defaultRemoteNoiseSuppression: v)),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(context.l10n.voiceJoinInitialState, style: context.mvText.dim),
        const SizedBox(height: 6),
        KeyedSubtree(
          key: const Key('voiceSettings.joinMuteMode'),
          child: DropdownButtonFormField<VoiceJoinMuteMode>(
            key: ValueKey(settings.joinMuteMode),
            initialValue: settings.joinMuteMode,
            isExpanded: true,
            dropdownColor: context.mvColors.cardRaised,
            items: [
              DropdownMenuItem(
                value: VoiceJoinMuteMode.speakerMuted,
                child: Text(
                  context.l10n.voiceJoinSpeakerMuted,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              DropdownMenuItem(
                value: VoiceJoinMuteMode.micMuted,
                child: Text(
                  context.l10n.voiceJoinMicMuted,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              DropdownMenuItem(
                value: VoiceJoinMuteMode.none,
                child: Text(
                  context.l10n.voiceJoinNone,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            onChanged: (v) {
              if (v != null) {
                unawaited(_update((s) => s.copyWith(joinMuteMode: v)));
              }
            },
          ),
        ),
        if (Platform.isAndroid) ...[
          const SizedBox(height: 24),
          Text(
            context.l10n.voiceSettingsBackgroundCallTitle,
            style: context.mvText.dim,
          ),
          const SizedBox(height: 6),
          _BatteryOptimizationCard(
            ignoring: _ignoringBatteryOptimizations,
            onOpenSettings: () => unawaited(_openBatteryOptimizationSettings()),
          ),
        ],
      ],
    );
    return widget.embedded
        ? body
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: body,
            ),
          );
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
              gradient: on ? context.mvColors.accentGradient : null,
              borderRadius: MvRadius.brPill,
            ),
            alignment: Alignment.center,
            child: Text(
              '${on ? '●' : '○'} $label',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: on
                    ? context.mvColors.onAccent
                    : context.mvColors.textMuted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.mvColors.input,
        borderRadius: MvRadius.brPill,
        border: Border.all(color: context.mvColors.border),
      ),
      child: Row(
        children: [
          seg(VoiceInputMode.vad, context.l10n.voiceInputModeVad),
          seg(VoiceInputMode.pushToTalk, context.l10n.voiceInputModePtt),
        ],
      ),
    );
  }
}

/// 入力レベル（グラデーション）としきい値つまみ。
class _VadMeter extends StatelessWidget {
  const _VadMeter({
    required this.level,
    required this.threshold,
    required this.onChanged,
  });
  final Stream<double> level;
  final double threshold;
  final ValueChanged<double> onChanged;

  double _frac(double db) =>
      ((db - _minDb) / (_maxDb - _minDb)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        void set(double dx) => onChanged(
          (_minDb + (dx / w).clamp(0, 1) * (_maxDb - _minDb)).roundToDouble(),
        );
        return GestureDetector(
          onTapDown: (d) => set(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => set(d.localPosition.dx),
          child: SizedBox(
            height: 26,
            child: StreamBuilder<double>(
              stream: level,
              builder: (context, snap) {
                final lv = _frac(snap.data ?? _minDb);
                final th = _frac(threshold);
                return Stack(
                  alignment: Alignment.centerLeft,
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: context.mvColors.input,
                        borderRadius: MvRadius.brPill,
                      ),
                    ),
                    ClipRRect(
                      borderRadius: MvRadius.brPill,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        widthFactor: lv,
                        child: Container(
                          width: w,
                          height: 12,
                          decoration: BoxDecoration(
                            gradient: context.mvColors.meterGradient,
                          ),
                        ),
                      ),
                    ),
                    // しきい値より下は暗くする。
                    Positioned(
                      left: 0,
                      width: w * th,
                      child: Container(
                        height: 12,
                        decoration: BoxDecoration(
                          color: context.mvColors.background.withValues(
                            alpha: 0.55,
                          ),
                          borderRadius: const BorderRadius.horizontal(
                            left: MvRadius.pill,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: (w * th - 11).clamp(0, w - 22),
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: context.mvColors.accentBright,
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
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
        ? context.l10n.voicePttAndroidNote
        : isWayland
        ? context.l10n.voicePttWaylandNote
        : context.l10n.voicePttGlobalNote;
    return MvCard(
      shadow: false,
      color: context.mvColors.cardRaised,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Focus(
        focusNode: _focus,
        onKeyEvent: (node, e) {
          if (!_recording || e is! KeyDownEvent) return KeyEventResult.ignored;
          widget.onChanged(PttKeys.nameOf(e.physicalKey));
          setState(() => _recording = false);
          return KeyEventResult.handled;
        },
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              context.l10n.voicePttShortcut,
              style: const TextStyle(fontSize: 13),
            ),
            InkWell(
              borderRadius: MvRadius.brPill,
              onTap: () {
                setState(() => _recording = true);
                _focus.requestFocus();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: context.mvColors.accentSurface,
                  borderRadius: MvRadius.brPill,
                  border: Border.all(
                    color: _recording
                        ? context.mvColors.warning
                        : context.mvColors.accentBright,
                  ),
                ),
                child: Text(
                  _recording
                      ? context.l10n.voicePttPressKey
                      : PttKeys.label(widget.keyName),
                  style: context.mvText.code.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            Text(
              note,
              style: TextStyle(fontSize: 11, color: context.mvColors.warning),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoiseSuppressionSwitch extends StatelessWidget {
  const _NoiseSuppressionSwitch({
    required this.value,
    required this.rnnoiseEnabled,
    required this.onChanged,
  });

  final NoiseSuppressionMode value;
  final bool rnnoiseEnabled;
  final ValueChanged<NoiseSuppressionMode> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(NoiseSuppressionMode m, String label, {bool enabled = true}) {
      final on = m == value;
      return Expanded(
        child: Tooltip(
          message: enabled ? '' : context.l10n.voiceRnnoiseNotSupported,
          child: GestureDetector(
            onTap: enabled ? () => onChanged(m) : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                gradient: on ? context.mvColors.accentGradient : null,
                borderRadius: MvRadius.brPill,
              ),
              alignment: Alignment.center,
              child: Text(
                '${on ? '●' : '○'} $label',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: on
                      ? context.mvColors.onAccent
                      : enabled
                      ? context.mvColors.textMuted
                      : context.mvColors.textDim,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.mvColors.input,
        borderRadius: MvRadius.brPill,
        border: Border.all(color: context.mvColors.border),
      ),
      child: Row(
        children: [
          seg(NoiseSuppressionMode.off, context.l10n.voiceOff),
          seg(
            NoiseSuppressionMode.rnnoise,
            rnnoiseEnabled
                ? 'RNNoise'
                : context.l10n.voiceNoiseSuppressionWebrtc,
          ),
        ],
      ),
    );
  }
}

class _InputGainCard extends StatefulWidget {
  const _InputGainCard({
    required this.gainDb,
    required this.enabled,
    required this.liveUpdate,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double gainDb;
  final bool enabled;

  /// true のときドラッグ中にリアルタイム反映する（RNNoise 稼働中）。
  /// false のときは 0 dB 跨ぎのトラック再起動連発を防ぐため onChangeEnd で反映する。
  final bool liveUpdate;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  State<_InputGainCard> createState() => _InputGainCardState();
}

class _InputGainCardState extends State<_InputGainCard> {
  double? _draggingDb;

  static double _roundHalfDb(double db) => (db * 2).round() / 2;

  static String _formatDb(double db) {
    final rounded = _roundHalfDb(db);
    final sign = rounded >= 0 ? '+' : '';
    return '$sign${rounded.toStringAsFixed(1)} dB';
  }

  @override
  Widget build(BuildContext context) {
    final clamped = clampMicInputGainDb(_draggingDb ?? widget.gainDb);
    final boosted = widget.enabled && clamped > 0.05;
    return MvCard(
      shadow: false,
      color: context.mvColors.cardRaised,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.voiceMicGain,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                _formatDb(clamped),
                style: boosted
                    ? context.mvText.code.copyWith(
                        color: context.mvColors.warning,
                      )
                    : context.mvText.code,
              ),
            ],
          ),
          Slider(
            min: kMinMicInputGainDb,
            max: kMaxMicInputGainDb,
            value: clamped,
            activeColor: boosted ? context.mvColors.warning : null,
            onChanged: widget.enabled
                ? (v) {
                    final rounded = _roundHalfDb(v);
                    if (rounded == clamped) return;
                    if (widget.liveUpdate) {
                      widget.onChanged(rounded);
                    } else {
                      setState(() => _draggingDb = rounded);
                    }
                  }
                : null,
            onChangeEnd: widget.enabled
                ? (v) {
                    final rounded = _roundHalfDb(v);
                    if (_draggingDb != null) setState(() => _draggingDb = null);
                    widget.onChangeEnd(rounded);
                  }
                : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('-24 dB', style: context.mvText.handle),
                InkWell(
                  borderRadius: MvRadius.brSm,
                  onTap: widget.enabled
                      ? () {
                          if (_draggingDb != null) {
                            setState(() => _draggingDb = null);
                          }
                          widget.onChangeEnd(kDefaultMicInputGainDb);
                        }
                      : null,
                  child: Tooltip(
                    message: context.l10n.voiceResetGain,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        '0 dB',
                        style: widget.enabled
                            ? context.mvText.handle.copyWith(
                                color: context.mvColors.textMuted,
                              )
                            : context.mvText.handle,
                      ),
                    ),
                  ),
                ),
                Text('+24 dB', style: context.mvText.handle),
              ],
            ),
          ),
          if (!widget.enabled) ...[
            const SizedBox(height: 6),
            Text(
              context.l10n.voiceMicGainUnsupported,
              style: TextStyle(fontSize: 11, color: context.mvColors.textDim),
            ),
          ],
        ],
      ),
    );
  }
}

/// Android のバッテリー最適化（Doze）除外状態と設定画面への導線。
class _BatteryOptimizationCard extends StatelessWidget {
  const _BatteryOptimizationCard({
    required this.ignoring,
    required this.onOpenSettings,
  });

  /// 除外済みなら true、未除外なら false、読み込み中は null。
  final bool? ignoring;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (icon, color, message) = switch (ignoring) {
      true => (
        Icons.battery_saver_rounded,
        context.mvColors.online,
        l10n.voiceSettingsBatteryExempt,
      ),
      false => (
        Icons.battery_alert_rounded,
        context.mvColors.warning,
        l10n.voiceSettingsBatteryNotExempt,
      ),
      null => (
        Icons.battery_unknown_rounded,
        context.mvColors.textDim,
        l10n.voiceSettingsBatteryChecking,
      ),
    };
    return MvCard(
      shadow: false,
      color: context.mvColors.cardRaised,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(message, style: const TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              borderRadius: MvRadius.brPill,
              onTap: onOpenSettings,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: context.mvColors.accentSurface,
                  borderRadius: MvRadius.brPill,
                  border: Border.all(color: context.mvColors.accentBright),
                ),
                child: Text(
                  l10n.voiceSettingsOpenBatterySettings,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: context.mvColors.accentText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
