// ThreadPanel のスクロール・フォーカステスト用の共通ヘルパー。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/app/theme.dart';
import 'package:sardry/app/widgets/mv_avatar.dart';
import 'package:sardry/core/client_manager.dart';
import 'package:sardry/features/chat/thread_panel.dart';
import 'package:sardry/features/chat/timeline_controller.dart';
import 'package:sardry/features/shell/member_list.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';

const threadPanelTestRoomId = '!room:example.org';
const threadPanelTestAlice = '@alice:example.org';
const threadPanelTestBob = '@bob:example.org';
const threadPanelTestRootId = r'$threadRoot';

class ThreadPanelTestClient extends Mock implements Client {}

class ThreadPanelTestRoom extends Mock implements Room {}

class ThreadPanelTestTimeline extends Mock implements Timeline {}

class ThreadPanelTestTimelineNotifier extends TimelineNotifier {
  ThreadPanelTestTimelineNotifier(super.roomId, this._data);

  TimelineData _data;

  @override
  Future<TimelineData> build() async => _data;

  void emit(TimelineData data) {
    _data = data;
    state = AsyncData(data);
  }
}

/// ThreadPanel テスト用のモック・イベント生成・マウントヘルパー。
class ThreadPanelTestHarness {
  ThreadPanelTestHarness({
    this.roomId = threadPanelTestRoomId,
    this.rootId = threadPanelTestRootId,
  }) {
    room = ThreadPanelTestRoom();
    client = ThreadPanelTestClient();
    timeline = ThreadPanelTestTimeline();

    when(() => room.id).thenReturn(RoomId(roomId));
    when(() => room.client).thenReturn(client);
    when(() => client.formatLocalpart).thenReturn(false);
    when(() => client.mxidLocalPartFallback).thenReturn(false);
    when(() => room.unsafeGetUserFromMemoryOrFallback(any()))
        .thenAnswer((invocation) {
          final uid = invocation.positionalArguments.first as UserId;
          final name = uid == const UserId(threadPanelTestAlice)
              ? 'Alice'
              : uid == const UserId(threadPanelTestBob)
              ? 'Bob'
              : uid.toString();
          return User(uid, room: room, displayName: name);
        });
    _stubRoomAndClient();
    _stubTimeline();
  }

  final String roomId;
  final String rootId;

  late final ThreadPanelTestRoom room;
  late final ThreadPanelTestClient client;
  late final ThreadPanelTestTimeline timeline;

  List<Event> _events = const [];
  int _version = 0;
  ThreadPanelTestTimelineNotifier? _timelineNotifier;

  void _stubRoomAndClient() {
    when(() => client.userID).thenReturn(const UserId('@me:example.org'));
    when(() => client.getRoomById(RoomId(roomId))).thenReturn(room);
    when(() => client.rooms).thenReturn([room]);
    when(() => client.accountData).thenReturn({});
    when(() => client.encryption).thenReturn(null);
    when(() => client.encryptionEnabled).thenReturn(false);
    when(() => room.isUnread).thenReturn(false);
    when(() => room.notificationCount).thenReturn(0);
    when(() => room.getLocalizedDisplayname()).thenReturn('general');
    when(() => room.membership).thenReturn(Membership.join);
    when(() => room.isSpace).thenReturn(false);
    when(() => room.states).thenReturn({});
    when(() => room.spaceParents).thenReturn(const []);
    when(() => room.spaceChildren).thenReturn(const []);
    when(() => room.encrypted).thenReturn(false);
    when(() => room.canSendDefaultMessages).thenReturn(true);
    when(() => room.canSendEvent(any())).thenReturn(true);
    when(() => room.getPowerLevelByUserId(any())).thenReturn(PowerLevel.user);
    when(() => room.getState(any())).thenReturn(null);
    when(() => room.getState(any(), any())).thenReturn(null);
    when(() => room.canonicalAlias).thenReturn(const RoomAlias(''));
    when(() => room.requestParticipants(any(), any()))
        .thenAnswer((_) async => []);
  }

  void _stubTimeline() {
    when(() => timeline.events).thenAnswer((_) => _events);
    when(() => timeline.room).thenReturn(room);
    when(() => timeline.canRequestHistory).thenReturn(false);
    when(() => timeline.aggregatedEvents).thenReturn({});
    when(() => timeline.getEventById(any())).thenAnswer((invocation) async {
      final id = invocation.positionalArguments.first;
      for (final e in _events) {
        if (e.eventId == id) return e;
      }
      return null;
    });
  }

  Event makeEvent({
    required String id,
    required String sender,
    required int ts,
    String body = '',
    String type = EventTypes.Message,
    Map<String, Object?>? content,
  }) => Event(
    eventId: EventId(id),
    type: type,
    content: content ?? {'msgtype': 'm.text', 'body': body},
    senderId: UserId(sender),
    originServerTs: DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true),
    room: room,
  );

  Event rootEvent({String? id, String body = 'スレッド親'}) => makeEvent(
    id: id ?? rootId,
    sender: threadPanelTestAlice,
    ts: 1000,
    body: body,
  );

  Event replyEvent(int index, {String? rootEventId}) {
    final targetRootId = rootEventId ?? rootId;
    return makeEvent(
      id:
          r'$reply'
          '$index',
      sender: index.isEven ? threadPanelTestAlice : threadPanelTestBob,
      ts: 2000 + index * 1000,
      content: {
        'msgtype': MessageTypes.Text,
        'body': '返信 $index',
        'm.relates_to': {
          'rel_type': RelationshipTypes.thread,
          'event_id': targetRootId,
          'is_falling_back': true,
          'm.in_reply_to': {'event_id': targetRootId},
        },
      },
    );
  }

  ThreadPanelTestTimelineNotifier _prepareNotifier(List<Event> events) {
    _events = events;
    final notifier = ThreadPanelTestTimelineNotifier(
      roomId,
      TimelineData(timeline: timeline, version: _version++),
    );
    _timelineNotifier = notifier;
    return notifier;
  }

  /// スレッドのライブ返信一覧を差し替えて再描画する（新着追加の再現用）。
  void updateEvents(List<Event> events) {
    _events = events;
    final notifier = _timelineNotifier;
    if (notifier == null) {
      throw StateError('pumpPanel の前に updateEvents は呼べません');
    }
    notifier.emit(TimelineData(timeline: timeline, version: _version++));
  }

  Future<ProviderContainer> pumpPanel(
    WidgetTester tester, {
    required List<Event> events,
    required Future<List<Event>> Function() history,
    bool settle = true,
  }) async {
    final notifier = _prepareNotifier(events);
    final container = ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        syncTickProvider.overrideWith((ref) => const Stream<int>.empty()),
        timelineProvider(roomId).overrideWith(() => notifier),
        threadHistoryProvider((roomId: roomId, rootId: rootId))
            .overrideWith((ref) => history()),
        userAvatarFallbackProvider.overrideWith((ref, userId) async => null),
      ],
    );
    addTearDown(container.dispose);

    tester.view.physicalSize = const Size(420, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppBuiltinThemes.green.dark),
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 420,
              height: 420,
              child: Consumer(
                builder: (context, ref, _) {
                  final nav = ref.watch(navProvider);
                  return ThreadPanel(
                    roomId: roomId,
                    rootId: rootId,
                    focusEventId: nav.threadFocusEventId,
                    showHeader: false,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump();
    }
    return container;
  }

  /// RightColumn 経由で ThreadPanel にフォーカスが渡ることを確認するヘルパー。
  Future<ProviderContainer> pumpRightColumn(
    WidgetTester tester, {
    required List<Event> events,
    required Future<List<Event>> Function() history,
    String? focusEventId,
  }) async {
    final notifier = _prepareNotifier(events);
    final container = ProviderContainer(
      overrides: [
        clientProvider.overrideWithValue(client),
        syncTickProvider.overrideWith((ref) => const Stream<int>.empty()),
        timelineProvider(roomId).overrideWith(() => notifier),
        threadHistoryProvider((roomId: roomId, rootId: rootId))
            .overrideWith((ref) => history()),
        userAvatarFallbackProvider.overrideWith((ref, userId) async => null),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(navProvider.notifier)
        .openThread(rootId, focusEventId: focusEventId);

    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(AppBuiltinThemes.green.dark),
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Row(
              children: [
                const Expanded(child: SizedBox()),
                RightColumn(roomId: roomId, maxAvailableWidth: 600),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }
}
