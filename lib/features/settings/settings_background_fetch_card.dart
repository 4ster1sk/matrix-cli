// 設定画面のバックグラウンド自動取得カード（Android 限定）。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_card.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../platform/background_fetch_channel.dart';
import '../../platform/background_fetch_models.dart';
import '../../platform/notification_settings.dart';

String _formatTimestamp(int epochMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${dt.year}/${two(dt.month)}/${two(dt.day)} '
      '${two(dt.hour)}:${two(dt.minute)}';
}

String _standbyBucketLabel(
  AppLocalizations l10n,
  StandbyBucketKind kind,
) => switch (kind) {
  StandbyBucketKind.exempted => l10n.settingsBackgroundFetchStandbyExempted,
  StandbyBucketKind.active => l10n.settingsBackgroundFetchStandbyActive,
  StandbyBucketKind.workingSet => l10n.settingsBackgroundFetchStandbyWorkingSet,
  StandbyBucketKind.frequent => l10n.settingsBackgroundFetchStandbyFrequent,
  StandbyBucketKind.rare => l10n.settingsBackgroundFetchStandbyRare,
  StandbyBucketKind.restricted => l10n.settingsBackgroundFetchStandbyRestricted,
  StandbyBucketKind.never => l10n.settingsBackgroundFetchStandbyNever,
  StandbyBucketKind.unknown => l10n.settingsBackgroundFetchStandbyUnknown,
};

class SettingsBackgroundFetchCard extends ConsumerStatefulWidget {
  const SettingsBackgroundFetchCard({super.key});

  @override
  ConsumerState<SettingsBackgroundFetchCard> createState() =>
      _SettingsBackgroundFetchCardState();
}

class _SettingsBackgroundFetchCardState
    extends ConsumerState<SettingsBackgroundFetchCard> {
  late final TextEditingController _customController;
  final FocusNode _customFocus = FocusNode();
  int? _lastSyncedInterval;
  bool _customError = false;

  @override
  void initState() {
    super.initState();
    final initial =
        ref.read(backgroundFetchProvider).value?.intervalMinutes ??
        defaultBackgroundFetchIntervalMinutes;
    _lastSyncedInterval = initial;
    _customController = TextEditingController(text: '$initial');
  }

  @override
  void dispose() {
    _customController.dispose();
    _customFocus.dispose();
    super.dispose();
  }

  void _syncCustomField(int intervalMinutes) {
    if (_lastSyncedInterval == intervalMinutes) return;
    _lastSyncedInterval = intervalMinutes;
    if (!_customFocus.hasFocus) {
      _customController.text = '$intervalMinutes';
    }
  }

  Future<void> _applyCustomInterval() async {
    final parsed = parseBackgroundFetchInterval(_customController.text);
    if (parsed == null) {
      setState(() => _customError = true);
      return;
    }
    setState(() => _customError = false);
    _lastSyncedInterval = parsed;
    _customController.text = '$parsed';
    await ref.read(backgroundFetchProvider.notifier).setIntervalMinutes(parsed);
  }

  Future<void> _selectPreset(int minutes) async {
    setState(() => _customError = false);
    _lastSyncedInterval = minutes;
    _customController.text = '$minutes';
    await ref
        .read(backgroundFetchProvider.notifier)
        .setIntervalMinutes(minutes);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    final async = ref.watch(backgroundFetchProvider);
    final notificationsSetting = ref.watch(notificationSettingsProvider).value;
    ref.listen(backgroundFetchProvider, (_, next) {
      final status = next.value;
      if (status != null) _syncCustomField(status.intervalMinutes);
    });

    final status = async.value;
    if (status == null) {
      return MvCard(
        shadow: false,
        color: colors.cardRaised,
        padding: const EdgeInsets.all(14),
        child: async.hasError
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.settingsBackgroundFetchLoadFailed,
                    style: text.handle,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    key: const Key('settings.backgroundFetch.retry'),
                    onPressed: () => unawaited(
                      ref.read(backgroundFetchProvider.notifier).refresh(),
                    ),
                    child: Text(l10n.settingsBackgroundFetchRetry),
                  ),
                ],
              )
            : const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ),
              ),
      );
    }

    final notificationsEnabled =
        notificationsSetting?.enabled ?? status.notificationsEnabled;
    final controller = ref.read(backgroundFetchProvider.notifier);
    final intervalEnabled = status.enabled;

    return MvCard(
      shadow: false,
      color: colors.cardRaised,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.settingsBackgroundFetchTitle,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.settingsBackgroundFetchDescription(
                        status.intervalMinutes,
                      ),
                      style: text.handle,
                    ),
                  ],
                ),
              ),
              Semantics(
                label: l10n.settingsBackgroundFetchTitle,
                child: Switch(
                  key: const Key('settings.backgroundFetch.enabled'),
                  value: status.enabled,
                  onChanged: (v) => unawaited(controller.setEnabled(v)),
                ),
              ),
            ],
          ),
          if (!notificationsEnabled) ...[
            const SizedBox(height: 8),
            Text(
              l10n.settingsBackgroundFetchNotificationsOff,
              key: const Key('settings.backgroundFetch.notificationsOff'),
              style: text.dim,
            ),
          ],
          if (status.enabled && !status.notificationsPermissionGranted) ...[
            const SizedBox(height: 8),
            Container(
              key: const Key('settings.backgroundFetch.permissionWarning'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.dangerSurface,
                borderRadius: MvRadius.brLg,
                border: Border.all(color: colors.danger),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.settingsBackgroundFetchPermissionWarning,
                    style: TextStyle(fontSize: 12, color: colors.danger),
                  ),
                  const SizedBox(height: 6),
                  OutlinedButton(
                    key: const Key(
                      'settings.backgroundFetch.openNotificationSettings',
                    ),
                    onPressed: () =>
                        unawaited(controller.openNotificationSettings()),
                    child: Text(
                      l10n.settingsBackgroundFetchOpenNotificationSettings,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            l10n.settingsBackgroundFetchIntervalTitle,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final minutes in backgroundFetchIntervalPresets)
                ChoiceChip(
                  key: Key('settings.backgroundFetch.interval.$minutes'),
                  label: Text(
                    l10n.settingsBackgroundFetchIntervalPreset(minutes),
                  ),
                  selected: status.intervalMinutes == minutes,
                  onSelected: intervalEnabled
                      ? (_) => unawaited(_selectPreset(minutes))
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('settings.backgroundFetch.customInterval'),
                  controller: _customController,
                  focusNode: _customFocus,
                  enabled: intervalEnabled,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: l10n.settingsBackgroundFetchCustomIntervalLabel,
                    hintText: l10n.settingsBackgroundFetchCustomIntervalHint,
                    errorText: _customError
                        ? l10n.settingsBackgroundFetchIntervalError
                        : null,
                    isDense: true,
                  ),
                  onSubmitted: (_) => unawaited(_applyCustomInterval()),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: OutlinedButton(
                  key: const Key('settings.backgroundFetch.applyInterval'),
                  onPressed: intervalEnabled
                      ? () => unawaited(_applyCustomInterval())
                      : null,
                  child: Text(l10n.settingsBackgroundFetchApplyInterval),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            l10n.settingsBackgroundFetchIntervalEstimate(
              estimatedDailyFetchCount(status.intervalMinutes),
            ),
            key: const Key('settings.backgroundFetch.intervalEstimate'),
            style: text.dim,
          ),
          const SizedBox(height: 2),
          Text(l10n.settingsBackgroundFetchPresetEstimate, style: text.dim),
          if (!status.ignoringBatteryOptimizations) ...[
            const SizedBox(height: 4),
            Text(l10n.settingsBackgroundFetchPowerSavingNote, style: text.dim),
          ],
          const SizedBox(height: 12),
          _StatusRow(
            label: l10n.settingsBackgroundFetchLastSync,
            value: status.lastSyncAtMs == 0
                ? l10n.settingsBackgroundFetchNoValue
                : _formatTimestamp(status.lastSyncAtMs),
          ),
          _StatusRow(
            label: l10n.settingsBackgroundFetchNextSync,
            value: !status.enabled
                ? l10n.settingsBackgroundFetchNextOff
                : !notificationsEnabled
                ? l10n.settingsBackgroundFetchNextPausedNotifications
                : status.nextScheduledAtMs == 0
                ? l10n.settingsBackgroundFetchNoValue
                : _formatTimestamp(status.nextScheduledAtMs),
          ),
          if (status.consecutiveFailures >= 2) ...[
            const SizedBox(height: 6),
            Text(
              l10n.settingsBackgroundFetchFailureWarning(
                status.consecutiveFailures,
              ),
              key: const Key('settings.backgroundFetch.failureWarning'),
              style: TextStyle(fontSize: 12, color: colors.danger),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Text(
            l10n.settingsBackgroundFetchBatteryOptimizationTitle,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          if (!status.ignoringBatteryOptimizations) ...[
            Text(
              l10n.settingsBackgroundFetchBatteryOptimizationBody,
              style: text.handle,
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key(
                'settings.backgroundFetch.requestIgnoreBatteryOptimizations',
              ),
              onPressed: () =>
                  unawaited(controller.requestIgnoreBatteryOptimizations()),
              child: Text(
                l10n.settingsBackgroundFetchRequestIgnoreBatteryOptimizations,
              ),
            ),
          ] else
            Text(
              l10n.settingsBackgroundFetchBatteryOptimizationIgnored,
              key: const Key('settings.backgroundFetch.batteryIgnored'),
              style: text.handle,
            ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('settings.backgroundFetch.openAutoStart'),
            onPressed: () => unawaited(controller.openAutoStartSettings()),
            child: Text(l10n.settingsBackgroundFetchOpenAutoStart),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.settingsBackgroundFetchDiagnostic(
              _standbyBucketLabel(
                l10n,
                standbyBucketKindFromValue(status.standbyBucket),
              ),
            ),
            key: const Key('settings.backgroundFetch.standbyBucket'),
            style: text.dim,
          ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = context.appText;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: text.handle)),
          const SizedBox(width: 12),
          Text(value, style: text.handle),
        ],
      ),
    );
  }
}
