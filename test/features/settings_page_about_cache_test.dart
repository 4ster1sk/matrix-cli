// 設定画面のこのアプリについて節（キャッシュ使用量とクリア）の Widget テスト。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/responsive.dart';
import 'package:sardry/core/app_cache.dart';
import 'package:sardry/core/crash_log_settings.dart';
import 'package:sardry/core/crash_log_store.dart';
import 'package:sardry/features/settings/crash_logs_page.dart';
import 'package:sardry/features/settings/settings_about_section.dart';
import 'package:sardry/features/update/build_info.dart';
import 'package:sardry/features/update/update_providers.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart' show CrashLogger;
import 'package:shared_preferences/shared_preferences.dart';

class _MockAppCache extends Mock implements AppCache {}

class _FakeCrashLogger extends CrashLogger {
  _FakeCrashLogger()
    : super(supportDirectoryProvider: () async => Directory.systemTemp);

  final List<bool> calls = [];
  bool current = false;

  @override
  bool get enabled => current;

  @override
  Future<void> setEnabled(bool enabled) async {
    current = enabled;
    calls.add(enabled);
  }
}

class _RecordingCrashLogFilePicker implements CrashLogFilePicker {
  String? dialogTitle;
  String? fileName;
  String? mimeType;
  Uint8List? bytes;

  @override
  Future<bool> saveFile({
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    this.dialogTitle = dialogTitle;
    this.fileName = fileName;
    this.bytes = bytes;
    this.mimeType = mimeType;
    return true;
  }
}

class _EmptyCrashLogStore extends CrashLogStore {
  @override
  Future<List<CrashLogEntry>> listLogs() async => const [];

  @override
  Future<bool> openDirectory() async => false;
}

class _FailingListCrashLogStore extends CrashLogStore {
  @override
  Future<List<CrashLogEntry>> listLogs() async =>
      throw StateError('list failed');
}

class _FailingReadCrashLogStore extends CrashLogStore {
  _FailingReadCrashLogStore(this.entry);

  final CrashLogEntry entry;

  @override
  Future<List<CrashLogEntry>> listLogs() async => [entry];

  @override
  Future<String> readLog(CrashLogEntry entry) async =>
      throw StateError('read failed');
}

class _CompleterReadCrashLogStore extends CrashLogStore {
  _CompleterReadCrashLogStore(this.entries, this.readers);

  final List<CrashLogEntry> entries;
  final Map<String, Completer<String>> readers;

  @override
  Future<List<CrashLogEntry>> listLogs() async => entries;

  @override
  Future<String> readLog(CrashLogEntry entry) => readers[entry.path]!.future;
}

class _ControlledDeleteCrashLogStore extends CrashLogStore {
  _ControlledDeleteCrashLogStore(this.entry, this.gate);

  final CrashLogEntry entry;
  final Completer<void> gate;
  int deleteAllCalls = 0;

  @override
  Future<List<CrashLogEntry>> listLogs() async => [entry];

  @override
  Future<String> readLog(CrashLogEntry entry) async => 'body';

  @override
  Future<void> deleteAllLogs() async {
    deleteAllCalls++;
    await gate.future;
  }
}

Future<Directory> _tempSupportDir() async {
  final dir = Directory.systemTemp.createTempSync('sardry_settings_crash_');
  addTearDown(() async {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

Future<void> _writeCrashLog(
  Directory support,
  String name,
  String content,
) async {
  final crashDir = Directory('${support.path}/crash_logs');
  crashDir.createSync(recursive: true);
  File('${crashDir.path}/$name').writeAsStringSync(content);
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('ja'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpAbout(
    WidgetTester tester,
    AppCache cache, {
    CrashLogStore? crashStore,
    CrashLogger? crashLogger,
    BuildInfo buildInfo = const BuildInfo(),
    UpdateSettings updateSettings = const UpdateSettings(),
    List<Override> overrides = const [],
  }) async {
    final container = ProviderContainer(
      overrides: [
        appCacheProvider.overrideWithValue(cache),
        buildInfoProvider.overrideWithValue(buildInfo),
        updateSettingsProvider.overrideWithBuild(
          (ref, notifier) async => updateSettings,
        ),
        crashLogStoreProvider.overrideWithValue(
          crashStore ?? _EmptyCrashLogStore(),
        ),
        crashLoggerProvider.overrideWithValue(
          crashLogger ?? _FakeCrashLogger(),
        ),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SettingsAboutSection()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('画面を開いただけでは使用量を計算しない', (tester) async {
    final cache = _MockAppCache();
    await pumpAbout(tester, cache);

    expect(find.text(l10n.settingsAboutVersionTitle), findsOneWidget);
    expect(find.byKey(const Key('settings.about.version')), findsOneWidget);
    expect(find.text(l10n.settingsUpdateAutoCheck), findsOneWidget);
    final autoCheckSwitch = tester.widget<Switch>(
      find.byKey(const Key('settings.update.autoCheck')),
    );
    expect(autoCheckSwitch.onChanged, isNull);
    expect(find.text(l10n.settingsAboutCacheTitle), findsOneWidget);
    expect(find.text(l10n.settingsAboutCacheUsageUncalculated), findsOneWidget);
    expect(find.byKey(const Key('settings.cache.calculate')), findsOneWidget);
    expect(find.byKey(const Key('settings.cache.clear')), findsOneWidget);
    verifyNever(() => cache.usageBytes());
  });

  testWidgets('「使用量を計算」を押すと計算中表示になり、結果を表示する', (tester) async {
    final cache = _MockAppCache();
    final completer = Completer<int>();
    when(() => cache.usageBytes()).thenAnswer((_) => completer.future);
    await pumpAbout(tester, cache);

    await tester.tap(find.byKey(const Key('settings.cache.calculate')));
    await tester.pump();

    expect(find.text(l10n.settingsAboutCacheUsageCalculating), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const Key('settings.cache.calculate')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('settings.cache.clear')))
          .onPressed,
      isNull,
    );

    completer.complete(12 * 1024 * 1024 + 300 * 1024);
    await tester.pumpAndSettle();

    expect(find.text('12.3 MB'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const Key('settings.cache.calculate')),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('settings.cache.clear')))
          .onPressed,
      isNotNull,
    );
    verify(() => cache.usageBytes()).called(1);
  });

  testWidgets('「キャッシュをクリア」で clear を呼び、0 B と完了通知を表示する', (tester) async {
    final cache = _MockAppCache();
    final completer = Completer<void>();
    when(() => cache.usageBytes()).thenAnswer((_) async => 5 * 1024 * 1024);
    when(() => cache.clear()).thenAnswer((_) => completer.future);
    await pumpAbout(tester, cache);

    await tester.tap(find.byKey(const Key('settings.cache.calculate')));
    await tester.pumpAndSettle();
    expect(find.text('5.0 MB'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings.cache.clear')));
    await tester.pump();

    expect(find.text(l10n.settingsAboutCacheClearing), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const Key('settings.cache.calculate')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('settings.cache.clear')))
          .onPressed,
      isNull,
    );

    completer.complete();
    await tester.pumpAndSettle();

    verify(() => cache.clear()).called(1);
    expect(find.text('0 B'), findsOneWidget);
    expect(find.text(l10n.settingsAboutCacheCleared), findsOneWidget);
  });

  testWidgets('キャッシュのクリアに失敗するとエラーを表示し未計算に戻す', (tester) async {
    final cache = _MockAppCache();
    when(() => cache.usageBytes()).thenAnswer((_) async => 5 * 1024 * 1024);
    when(() => cache.clear()).thenAnswer((_) async => throw StateError('boom'));
    await pumpAbout(tester, cache);

    await tester.tap(find.byKey(const Key('settings.cache.calculate')));
    await tester.pumpAndSettle();
    expect(find.text('5.0 MB'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings.cache.clear')));
    await tester.pumpAndSettle();

    expect(
      find.text(l10n.settingsAboutCacheFailed('Bad state: boom')),
      findsOneWidget,
    );
    expect(find.text(l10n.settingsAboutCacheUsageUncalculated), findsOneWidget);
    expect(find.text('5.0 MB'), findsNothing);
    expect(find.text('0 B'), findsNothing);
  });

  testWidgets('使用量の計算に失敗するとエラーを表示し未計算のままにする', (tester) async {
    final cache = _MockAppCache();
    when(() => cache.usageBytes())
        .thenAnswer((_) async => throw StateError('ng'));
    await pumpAbout(tester, cache);

    await tester.tap(find.byKey(const Key('settings.cache.calculate')));
    await tester.pumpAndSettle();

    expect(
      find.text(l10n.settingsAboutCacheCalculateFailed('Bad state: ng')),
      findsOneWidget,
    );
    expect(find.text(l10n.settingsAboutCacheUsageUncalculated), findsOneWidget);
  });

  group('クラッシュログ', () {
    testWidgets('既定は ON で、Switch を切り替えると永続化されロガーへ反映される', (tester) async {
      final cache = _MockAppCache();
      final logger = _FakeCrashLogger();
      await pumpAbout(tester, cache, crashLogger: logger);

      final toggle = find.byKey(const Key('settings.crashLogs.enabled'));
      expect(toggle, findsOneWidget);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(
        find.text(l10n.settingsCrashLogsStatusEnabledNoLogs),
        findsOneWidget,
      );

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, isFalse);
      expect(logger.calls, [false]);
      expect(find.text(l10n.settingsCrashLogsStatusDisabled), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString(crashLogSettingsPrefsKey)!), {
        'enabled': false,
      });

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(logger.calls, [false, true]);
    });

    testWidgets('過去ログがあると状態表示とボタンが有効になり、確認後に全削除できる', (tester) async {
      final support = await _tempSupportDir();
      await _writeCrashLog(
        support,
        'crash_20260101_000000_000_flutter.log',
        'Authorization: Bearer SecretToken123456',
      );
      await _writeCrashLog(support, 'keep.txt', 'keep');
      final cache = _MockAppCache();
      final logger = _FakeCrashLogger();
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      await pumpAbout(
        tester,
        cache,
        crashStore: store,
        crashLogger: logger,
        overrides: [isDesktopPlatformProvider.overrideWithValue(true)],
      );

      expect(
        find.text(l10n.settingsCrashLogsStatusEnabledWithLogs(1)),
        findsOneWidget,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const Key('settings.crashLogs.view')),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const Key('settings.crashLogs.openFolder')),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const Key('settings.crashLogs.deleteAll')),
            )
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(const Key('settings.crashLogs.deleteAll')));
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.settingsCrashLogsDeleteAllConfirmTitle),
        findsOneWidget,
      );
      await tester.tap(find.text(l10n.commonCancel));
      await tester.pumpAndSettle();
      expect(
        File('${support.path}/crash_logs/crash_20260101_000000_000_flutter.log')
            .existsSync(),
        isTrue,
      );

      await tester.tap(find.byKey(const Key('settings.crashLogs.deleteAll')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.settingsCrashLogsDeleteAllConfirmAction));
      await tester.pumpAndSettle();
      expect(
        File('${support.path}/crash_logs/crash_20260101_000000_000_flutter.log')
            .existsSync(),
        isFalse,
      );
      expect(File('${support.path}/crash_logs/keep.txt').existsSync(), isTrue);
      expect(
        find.text(l10n.settingsCrashLogsStatusEnabledNoLogs),
        findsOneWidget,
      );
      expect(find.text(l10n.settingsCrashLogsDeletedAll), findsOneWidget);
    });

    testWidgets('フォルダを開くボタンはデスクトップ以外では表示しない', (tester) async {
      final support = await _tempSupportDir();
      final cache = _MockAppCache();
      final logger = _FakeCrashLogger();
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      SharedPreferences.setMockInitialValues({
        crashLogSettingsPrefsKey: jsonEncode({'enabled': true}),
      });
      await pumpAbout(
        tester,
        cache,
        crashStore: store,
        crashLogger: logger,
        overrides: [isDesktopPlatformProvider.overrideWithValue(false)],
      );
      expect(
        find.byKey(const Key('settings.crashLogs.openFolder')),
        findsNothing,
      );
    });

    testWidgets('デスクトップでは有効時にフォルダを開くボタンが押せる', (tester) async {
      final support = await _tempSupportDir();
      final cache = _MockAppCache();
      final logger = _FakeCrashLogger();
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      SharedPreferences.setMockInitialValues({
        crashLogSettingsPrefsKey: jsonEncode({'enabled': true}),
      });
      await pumpAbout(
        tester,
        cache,
        crashStore: store,
        crashLogger: logger,
        overrides: [isDesktopPlatformProvider.overrideWithValue(true)],
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const Key('settings.crashLogs.openFolder')),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('CrashLogsPage は広幅で一覧とプレビューを表示し、トークンをマスクする', (tester) async {
      final support = await _tempSupportDir();
      await _writeCrashLog(
        support,
        'crash_20260102_010203_004_flutter.log',
        'Authorization: Bearer PreviewSecret123456\nroom=!room:example.org',
      );
      await _writeCrashLog(
        support,
        'crash_20260101_010203_004_zone.log',
        'older log',
      );
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      final container = ProviderContainer(
        overrides: [
          crashLogStoreProvider.overrideWithValue(store),
          isDesktopPlatformProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CrashLogsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('crash_20260102_010203_004_flutter.log'), findsWidgets);
      expect(find.text('crash_20260101_010203_004_zone.log'), findsOneWidget);
      expect(find.text('flutter'), findsWidgets);
      final preview = tester.widget<SelectableText>(
        find.byType(SelectableText),
      );
      expect(preview.data, contains('[REDACTED]'));
      expect(preview.data, isNot(contains('PreviewSecret123456')));
      expect(preview.data, contains('!room:example.org'));
    });

    testWidgets('CrashLogsPage はコピー・書き出し・個別削除できる', (tester) async {
      final support = await _tempSupportDir();
      await _writeCrashLog(
        support,
        'crash_20260102_010203_004_flutter.log',
        'password=ExportSecret123456',
      );
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final picker = _RecordingCrashLogFilePicker();
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
        filePicker: picker,
      );
      final clipboardCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboardCalls.add(call);
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final container = ProviderContainer(
        overrides: [crashLogStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CrashLogsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('crashLogs.copy')));
      await tester.pumpAndSettle();
      expect(clipboardCalls, hasLength(1));
      expect(
        (clipboardCalls.single.arguments as Map)['text'],
        contains('[REDACTED]'),
      );
      expect(find.text(l10n.settingsCrashLogsCopied), findsOneWidget);

      await tester.tap(find.byKey(const Key('crashLogs.save')));
      await tester.pumpAndSettle();
      expect(picker.dialogTitle, l10n.settingsCrashLogsExportDialogTitle);
      expect(utf8.decode(picker.bytes!), isNot(contains('ExportSecret123456')));
      expect(utf8.decode(picker.bytes!), contains('[REDACTED]'));

      await tester.tap(find.byKey(const Key('crashLogs.delete')));
      await tester.pumpAndSettle();
      expect(
        File('${support.path}/crash_logs/crash_20260102_010203_004_flutter.log')
            .existsSync(),
        isFalse,
      );
      expect(find.text(l10n.settingsCrashLogsEmpty), findsOneWidget);
    });

    testWidgets('CrashLogsPage は狭幅で一覧から詳細へ遷移できる', (tester) async {
      final support = await _tempSupportDir();
      await _writeCrashLog(
        support,
        'crash_20260102_010203_004_flutter.log',
        'detail body',
      );
      tester.view.physicalSize = const Size(500, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      final container = ProviderContainer(
        overrides: [crashLogStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CrashLogsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
      await tester.tap(
        find.byKey(
          const Key('crashLogs.entry.crash_20260102_010203_004_flutter.log'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.settingsCrashLogsDetailTitle), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        'detail body',
      );
    });

    testWidgets('CrashLogsPage は一覧読み込み失敗と本文読み込み失敗を表示する', (tester) async {
      Future<void> pumpPage(CrashLogStore store) async {
        final container = ProviderContainer(
          overrides: [crashLogStoreProvider.overrideWithValue(store)],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('ja'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: CrashLogsPage(key: UniqueKey()),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpPage(_FailingListCrashLogStore());
      expect(
        find.text(l10n.settingsCrashLogsLoadFailed('Bad state: list failed')),
        findsOneWidget,
      );

      await pumpPage(
        _FailingReadCrashLogStore(
          CrashLogEntry(
            path: '/tmp/does-not-matter.log',
            fileName: 'crash_20260102_010203_004_flutter.log',
            source: 'flutter',
            timestamp: DateTime.utc(2026, 1, 2, 1, 2, 3, 4),
            sizeBytes: 10,
          ),
        ),
      );
      expect(
        find.text(l10n.settingsCrashLogsReadFailed('Bad state: read failed')),
        findsOneWidget,
      );
    });

    testWidgets('CrashLogsPage は古いプレビュー読み込み結果で新しい選択を上書きしない', (tester) async {
      final newest = CrashLogEntry(
        path: '/tmp/crash_20260102_010203_004_flutter.log',
        fileName: 'crash_20260102_010203_004_flutter.log',
        source: 'flutter',
        timestamp: DateTime.utc(2026, 1, 2, 1, 2, 3, 4),
        sizeBytes: 10,
      );
      final older = CrashLogEntry(
        path: '/tmp/crash_20260101_010203_004_zone.log',
        fileName: 'crash_20260101_010203_004_zone.log',
        source: 'zone',
        timestamp: DateTime.utc(2026, 1, 1, 1, 2, 3, 4),
        sizeBytes: 10,
      );
      final readers = {
        newest.path: Completer<String>(),
        older.path: Completer<String>(),
      };
      final store = _CompleterReadCrashLogStore([newest, older], readers);
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer(
        overrides: [crashLogStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CrashLogsPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(Key('crashLogs.entry.${older.fileName}')));
      await tester.pump();
      readers[older.path]!.complete('new selection body');
      await tester.pumpAndSettle();
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        'new selection body',
      );
      readers[newest.path]!.complete('stale old body');
      await tester.pumpAndSettle();
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        'new selection body',
      );
    });

    testWidgets('CrashLogsPage の一括削除は busy 中に連打しても二重実行しない', (tester) async {
      final entry = CrashLogEntry(
        path: '/tmp/crash_20260102_010203_004_flutter.log',
        fileName: 'crash_20260102_010203_004_flutter.log',
        source: 'flutter',
        timestamp: DateTime.utc(2026, 1, 2, 1, 2, 3, 4),
        sizeBytes: 10,
      );
      final gate = Completer<void>();
      final store = _ControlledDeleteCrashLogStore(entry, gate);
      final container = ProviderContainer(
        overrides: [crashLogStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CrashLogsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('crashLogs.deleteAll')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.settingsCrashLogsDeleteAllConfirmAction));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('crashLogs.deleteAll')))
            .onPressed,
        isNull,
      );
      await tester.tap(
        find.byKey(const Key('crashLogs.deleteAll')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(store.deleteAllCalls, 1);
      gate.complete();
      await tester.pumpAndSettle();
      expect(store.deleteAllCalls, 1);
    });

    testWidgets('設定保存に失敗すると Switch が元に戻り失敗スナックバーを表示する', (tester) async {
      final cache = _MockAppCache();
      final logger = _FakeCrashLogger()..current = true;
      await pumpAbout(
        tester,
        cache,
        crashLogger: logger,
        overrides: [
          crashLogSettingsPersisterProvider.overrideWithValue(
            (_, _) async => false,
          ),
        ],
      );

      final toggle = find.byKey(const Key('settings.crashLogs.enabled'));
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(toggle).value, isTrue);
      expect(logger.calls, isEmpty);
      expect(
        find.text(l10n.settingsCrashLogsSaveSettingsFailed),
        findsOneWidget,
      );
    });

    testWidgets('フォルダを開けない（openDirectory が false）ときにスナックバーを表示する', (
      tester,
    ) async {
      final cache = _MockAppCache();
      final logger = _FakeCrashLogger();
      final store = _EmptyCrashLogStore();
      await pumpAbout(
        tester,
        cache,
        crashStore: store,
        crashLogger: logger,
        overrides: [isDesktopPlatformProvider.overrideWithValue(true)],
      );

      await tester.tap(find.byKey(const Key('settings.crashLogs.openFolder')));
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.settingsCrashLogsOpenFolderUnavailable),
        findsOneWidget,
      );
    });

    testWidgets('カード側の「すべて削除」はダイアログ表示中に二重オープンしない', (tester) async {
      final support = await _tempSupportDir();
      await _writeCrashLog(
        support,
        'crash_20260101_000000_000_flutter.log',
        'body',
      );
      final cache = _MockAppCache();
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      await pumpAbout(tester, cache, crashStore: store);

      final deleteButton = find.byKey(
        const Key('settings.crashLogs.deleteAll'),
      );
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.widget<OutlinedButton>(deleteButton).onPressed, isNull);
      await tester.tap(find.text(l10n.commonCancel));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.widget<OutlinedButton>(deleteButton).onPressed, isNotNull);
    });

    testWidgets('狭幅で CrashLogDetailPage から個別削除すると一覧へ戻り再読み込みされる', (
      tester,
    ) async {
      final support = await _tempSupportDir();
      await _writeCrashLog(
        support,
        'crash_20260102_010203_004_flutter.log',
        'narrow delete body',
      );
      final store = CrashLogStore(
        supportDirectoryProvider: () async => support,
      );
      final container = ProviderContainer(
        overrides: [crashLogStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CrashLogsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('crash_20260102_010203_004_flutter.log'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.settingsCrashLogsDetailTitle), findsOneWidget);

      await tester.tap(find.byKey(const Key('crashLogs.delete')));
      await tester.pumpAndSettle();

      expect(find.text(l10n.settingsCrashLogsDetailTitle), findsNothing);
      expect(find.text(l10n.settingsCrashLogsEmpty), findsOneWidget);
    });
  });

  group('アップデート確認', () {
    const nightlyBuildInfo = BuildInfo(
      channel: BuildChannel.nightly,
      versionName: '2026.12.13+100',
      buildNumber: 100,
      commitSha: 'aaaaaaa1111',
      repository: 'o/r',
    );

    testWidgets('Nightly ビルドで確認が無効でも、無効メッセージを出さず「今すぐ確認」を表示する', (tester) async {
      final cache = _MockAppCache();
      await pumpAbout(
        tester,
        cache,
        buildInfo: nightlyBuildInfo,
        updateSettings: const UpdateSettings(enabled: false),
      );

      expect(find.text('新しいビルドを確かめない設定になっています。'), findsNothing);
      expect(find.textContaining('確認しています'), findsNothing);
      expect(find.textContaining('最新のビルド'), findsNothing);
      expect(find.textContaining('確認できませんでした'), findsNothing);
      expect(find.text(l10n.settingsUpdateCheckNow), findsOneWidget);
      final autoCheckSwitch = tester.widget<Switch>(
        find.byKey(const Key('settings.update.autoCheck')),
      );
      expect(autoCheckSwitch.value, isFalse);
      expect(autoCheckSwitch.onChanged, isNotNull);
    });

    testWidgets('確認が無効のまま「今すぐ確認」を押すと実際に確認し、確認中と結果を表示する', (tester) async {
      final cache = _MockAppCache();
      var calls = 0;
      final response = Completer<http.Response>();
      await pumpAbout(
        tester,
        cache,
        buildInfo: nightlyBuildInfo,
        updateSettings: const UpdateSettings(enabled: false),
        overrides: [
          updateHttpClientProvider.overrideWithValue(
            MockClient((_) {
              calls++;
              return response.future;
            }),
          ),
        ],
      );

      await tester.tap(find.text(l10n.settingsUpdateCheckNow));
      await tester.pump();

      expect(calls, 1);
      expect(find.text(l10n.settingsUpdateStatusChecking), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, l10n.settingsUpdateCheckNow),
            )
            .onPressed,
        isNull,
      );

      response.complete(
        http.Response(
          jsonEncode({
            'version': '2026.12.13+120',
            'build': 120,
            'commit': 'bbbbbbbcccc',
          }),
          200,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(l10n.settingsUpdateStatusAvailable(120, 'bbbbbbb')),
        findsOneWidget,
      );
      expect(find.text(l10n.updateOpenDownloadPage), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, l10n.settingsUpdateCheckNow),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('Nightly ビルドで確認が有効でも「今すぐ確認」を表示する', (tester) async {
      final cache = _MockAppCache();
      await pumpAbout(
        tester,
        cache,
        buildInfo: nightlyBuildInfo,
        updateSettings: const UpdateSettings(enabled: true),
      );

      expect(find.textContaining('確認しています'), findsNothing);
      expect(find.textContaining('最新のビルド'), findsNothing);
      expect(find.textContaining('確認できませんでした'), findsNothing);
      expect(find.text(l10n.settingsUpdateCheckNow), findsOneWidget);
      final autoCheckSwitch = tester.widget<Switch>(
        find.byKey(const Key('settings.update.autoCheck')),
      );
      expect(autoCheckSwitch.value, isTrue);
      expect(autoCheckSwitch.onChanged, isNotNull);
    });

    testWidgets('開発ビルドでは状態メッセージを表示せず、確認ボタンを出さない', (tester) async {
      final cache = _MockAppCache();
      await pumpAbout(tester, cache);

      expect(find.textContaining('Nightly ビルドではない'), findsNothing);
      expect(find.textContaining('確認しています'), findsNothing);
      expect(find.textContaining('最新のビルド'), findsNothing);
      expect(find.textContaining('確認できませんでした'), findsNothing);
      expect(find.text(l10n.settingsUpdateCheckNow), findsNothing);
      final autoCheckSwitch = tester.widget<Switch>(
        find.byKey(const Key('settings.update.autoCheck')),
      );
      expect(autoCheckSwitch.onChanged, isNull);
    });
  });
}
