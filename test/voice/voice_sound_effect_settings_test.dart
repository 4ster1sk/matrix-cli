// 音声設定の効果音音量スライダーと永続化の Widget テスト。

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/theme.dart';
import 'package:sardry/features/voice/audio_settings.dart';
import 'package:sardry/features/voice/ui/voice_settings_page.dart';
import 'package:sardry/features/voice/voice_controller.dart';
import 'package:sardry/features/voice/voice_providers.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockVoiceController extends Mock implements VoiceController {}

void main() {
  late _MockVoiceController vc;

  setUpAll(() {
    registerFallbackValue(const AudioSettings());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'audio_settings.v1': jsonEncode(
        const AudioSettings(soundEffectVolume: 0.5).toJson(),
      ),
    });
    vc = _MockVoiceController();
    when(() => vc.settings).thenReturn(const AudioSettings());
    when(() => vc.audioDevicesChanged).thenAnswer((_) => const Stream.empty());
    when(() => vc.inputLevelDb).thenAnswer((_) => const Stream.empty());
    when(() => vc.listAudioDevices()).thenAnswer((_) async => const []);
    when(() => vc.startMicTest()).thenAnswer((_) async {});
    when(() => vc.stopMicTest()).thenAnswer((_) async {});
    when(() => vc.updateSettings(any())).thenAnswer((_) async {});
  });

  Future<void> pumpSettingsPage(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [voiceControllerProvider.overrideWithValue(vc)],
        child: MaterialApp(
          theme: buildMvTheme(),
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: VoiceSettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('効果音音量スライダーを動かすと AudioSettings が更新され、100% に戻せる', (tester) async {
    await pumpSettingsPage(tester);

    final cardFinder = find.byKey(const Key('voiceSettings.soundEffectVolume'));
    await tester.scrollUntilVisible(cardFinder, 200);
    expect(cardFinder, findsOneWidget);

    final l10n = lookupAppLocalizations(const Locale('ja'));
    expect(
      find.descendant(
        of: cardFinder,
        matching: find.text(l10n.voiceSoundEffectVolume),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: cardFinder, matching: find.text('50%')),
      findsOneWidget,
    );

    final sliderFinder = find.byKey(const Key('voiceSoundEffectVolume.slider'));
    final slider = tester.widget<Slider>(sliderFinder);
    expect(slider.value, 0.5);

    slider.onChanged!(0.3);
    await tester.pump();
    expect(
      find.descendant(of: cardFinder, matching: find.text('30%')),
      findsOneWidget,
    );
    slider.onChangeEnd!(0.3);
    await tester.pumpAndSettle();

    verify(
      () => vc.updateSettings(
        any(
          that: isA<AudioSettings>().having(
            (s) => s.soundEffectVolume,
            'soundEffectVolume',
            closeTo(0.3, 1e-9),
          ),
        ),
      ),
    ).called(greaterThanOrEqualTo(1));

    final resetFinder = find.byKey(const Key('voiceSoundEffectVolume.reset'));
    await tester.ensureVisible(resetFinder);
    await tester.tap(resetFinder);
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: cardFinder, matching: find.text('100%')),
      findsWidgets,
    );
    verify(
      () => vc.updateSettings(
        any(
          that: isA<AudioSettings>().having(
            (s) => s.soundEffectVolume,
            'soundEffectVolume',
            1.0,
          ),
        ),
      ),
    ).called(greaterThanOrEqualTo(1));
  });

  testWidgets('0% まで下げるとスライダーと表示が 0% になる', (tester) async {
    await pumpSettingsPage(tester);

    final cardFinder = find.byKey(const Key('voiceSettings.soundEffectVolume'));
    await tester.scrollUntilVisible(cardFinder, 200);
    final slider = tester.widget<Slider>(
      find.byKey(const Key('voiceSoundEffectVolume.slider')),
    );
    slider.onChanged!(0.0);
    await tester.pump();
    expect(
      find.descendant(of: cardFinder, matching: find.text('0%')),
      findsWidgets,
    );
  });
}
