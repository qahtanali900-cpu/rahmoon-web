import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rahmoon_web/chat_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _baseUrl = 'https://unit-test.supabase.co';
const _key = 'test-publishable-key';

Map<String, dynamic> _messageRow({
  String id = 'message-1',
  String senderId = 'current-user',
  String content = 'مرحبا',
  String createdAt = '2026-11-30T12:00:00Z',
}) => {
  'id': id,
  'conversation_id': 'conversation-1',
  'sender_id': senderId,
  'content': content,
  'created_at': createdAt,
  'deleted_at': null,
};

http.Response _json(http.Request request, Object body, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );

void main() {
  late SupabaseClient client;
  late MockClient transport;

  tearDown(() {
    client.auth.dispose();
    transport.close();
  });

  test('loads newest page in chronological display order and excludes self receipts', () async {
    transport = MockClient((request) async {
      if (request.url.path.endsWith('/messages')) {
        expect(
          request.url.queryParameters['order'],
          'created_at.desc.nullslast,id.desc.nullslast',
        );
        expect(request.url.queryParameters['limit'], '50');
        return _json(request, [
          _messageRow(id: 'message-2', createdAt: '2026-11-30T12:02:00Z'),
          _messageRow(id: 'message-1', createdAt: '2026-11-30T12:01:00Z'),
        ]);
      }
      if (request.url.path.endsWith('/message_receipts')) {
        expect(request.url.queryParameters['user_id'], 'neq.current-user');
        return _json(request, [
          {
            'message_id': 'message-1',
            'user_id': 'current-user',
            'delivered_at': '2026-11-30T12:01:01Z',
            'read_at': '2026-11-30T12:01:20Z',
          },
          {
            'message_id': 'message-2',
            'user_id': 'other-user',
            'delivered_at': '2026-11-30T12:02:01Z',
            'read_at': '2026-11-30T12:03:00Z',
          },
        ]);
      }
      if (request.url.path.endsWith('/message_deletions')) {
        return _json(request, []);
      }
      return _json(request, []);
    });
    client = SupabaseClient(_baseUrl, _key, httpClient: transport);

    final messages = await ChatService(client)
        .loadMessages('conversation-1', 'current-user', limit: 50);

    expect(messages.map((message) => message.id), ['message-1', 'message-2']);
    expect(messages.first.deliveredAt, isNull);
    expect(messages.last.deliveredAt, isNotNull);
    expect(messages.last.readAt, isNotNull);
  });

  test(
    'an own receipt is never generated or treated as recipient delivery',
    () async {
      var receiptCalls = 0;
      transport = MockClient((request) async {
        if (request.url.path.endsWith('/messages')) {
          return _json(request, _messageRow(id: 'stable-id'), status: 201);
        }
        if (request.url.path.endsWith('/message_receipts')) {
          receiptCalls++;
        }
        return _json(request, []);
      });
      client = SupabaseClient(_baseUrl, _key, httpClient: transport);

      final message = await ChatService(client).sendTextMessage(
        messageId: 'stable-id',
        conversationId: 'conversation-1',
        senderId: 'current-user',
        content: 'رسالة جديدة',
      );

      expect(message.id, 'stable-id');
      expect(message.deliveredAt, isNull);
      expect(message.readAt, isNull);
      expect(receiptCalls, 0);
    },
  );

  test(
    'recovers a message saved before a lost response by its stable ID',
    () async {
      var saved = _messageRow(id: 'stable-id', content: 'مرة واحدة');
      var insertCalls = 0;
      transport = MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path.endsWith('/messages')) {
          insertCalls++;
          expect(jsonDecode(request.body)['id'], 'stable-id');
          throw http.ClientException('Connection dropped after commit');
        }
        if (request.method == 'GET' && request.url.path.endsWith('/messages')) {
          expect(request.url.queryParameters['id'], 'eq.stable-id');
          return _json(request, saved);
        }
        return _json(request, []);
      });
      client = SupabaseClient(_baseUrl, _key, httpClient: transport);

      final result = await ChatService(client).sendTextMessage(
        messageId: 'stable-id',
        conversationId: 'conversation-1',
        senderId: 'current-user',
        content: 'مرة واحدة',
      );

      expect(result.id, 'stable-id');
      expect(insertCalls, 1);
    },
  );

  test(
    'an uncertain retry reuses the same ID and reconciles a unique conflict',
    () async {
      final persisted = _messageRow(id: 'stable-id', content: 'رسالة');
      var insertCalls = 0;
      var lookupCalls = 0;
      final ids = <String>[];
      transport = MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path.endsWith('/messages')) {
          insertCalls++;
          final id = (jsonDecode(request.body) as Map)['id'].toString();
          ids.add(id);
          if (insertCalls == 1) {
            throw http.ClientException('Response lost');
          }
          return _json(request, {
            'code': '23505',
            'message': 'duplicate key',
          }, status: 409);
        }
        if (request.method == 'GET' && request.url.path.endsWith('/messages')) {
          lookupCalls++;
          return lookupCalls == 1
              ? _json(request, [])
              : _json(request, persisted);
        }
        return _json(request, []);
      });
      client = SupabaseClient(_baseUrl, _key, httpClient: transport);
      final service = ChatService(client);

      await expectLater(
        service.sendTextMessage(
          messageId: 'stable-id',
          conversationId: 'conversation-1',
          senderId: 'current-user',
          content: 'رسالة',
        ),
        throwsA(
          isA<ChatSendFailure>().having(
            (failure) => failure.outcomeUncertain,
            'uncertain result',
            isTrue,
          ),
        ),
      );

      final result = await service.sendTextMessage(
        messageId: 'stable-id',
        conversationId: 'conversation-1',
        senderId: 'current-user',
        content: 'رسالة',
      );
      expect(result.id, 'stable-id');
      expect(ids, ['stable-id', 'stable-id']);
    },
  );

  test(
    'a definite RLS rejection is reported as failed, not uncertain',
    () async {
      transport = MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path.endsWith('/messages')) {
          return _json(request, {
            'code': '42501',
            'message': 'permission denied',
          }, status: 403);
        }
        if (request.method == 'GET' && request.url.path.endsWith('/messages')) {
          return _json(request, []);
        }
        return _json(request, []);
      });
      client = SupabaseClient(_baseUrl, _key, httpClient: transport);

      await expectLater(
        ChatService(client).sendTextMessage(
          messageId: 'stable-id',
          conversationId: 'conversation-1',
          senderId: 'current-user',
          content: 'رسالة',
        ),
        throwsA(
          isA<ChatSendFailure>().having(
            (failure) => failure.outcomeUncertain,
            'uncertain result',
            isFalse,
          ),
        ),
      );
    },
  );

  test('loads only messages not deleted for the current user', () async {
    transport = MockClient((request) async {
      if (request.url.path.endsWith('/messages')) {
        return _json(request, [
          _messageRow(id: 'message-2', createdAt: '2026-11-30T12:02:00Z'),
          _messageRow(id: 'message-1', createdAt: '2026-11-30T12:01:00Z'),
        ]);
      }
      if (request.url.path.endsWith('/message_receipts')) {
        return _json(request, []);
      }
      if (request.url.path.endsWith('/message_deletions')) {
        expect(request.url.queryParameters['user_id'], 'eq.current-user');
        return _json(request, [
          {'message_id': 'message-1'},
        ]);
      }
      return _json(request, []);
    });
    client = SupabaseClient(_baseUrl, _key, httpClient: transport);

    final messages = await ChatService(client)
        .loadMessages('conversation-1', 'current-user');

    expect(messages.map((message) => message.id), ['message-2']);
  });

  test(
    'loads an older page strictly before the timestamp and ID cursor',
    () async {
      transport = MockClient((request) async {
        if (request.url.path.endsWith('/messages')) {
          expect(
            request.url.queryParameters['or'],
            '(created_at.lt.2026-11-30T12:00:00.000Z,and(created_at.eq.2026-11-30T12:00:00.000Z,id.lt.message-10))',
          );
          expect(
            request.url.queryParameters['order'],
            'created_at.desc.nullslast,id.desc.nullslast',
          );
          return _json(request, [
            _messageRow(id: 'message-9', createdAt: '2026-11-30T11:59:00Z'),
          ]);
        }
        return _json(request, []);
      });
      client = SupabaseClient(_baseUrl, _key, httpClient: transport);
      final cursor = ChatMessage(
        id: 'message-10',
        conversationId: 'conversation-1',
        senderId: 'current-user',
        content: 'newest',
        createdAt: DateTime.utc(2026, 11, 30, 12),
        deletedAt: null,
        deliveredAt: null,
        readAt: null,
      );

      final page = await ChatService(client).loadMessagePage(
        'conversation-1',
        'current-user',
        limit: 50,
        before: cursor,
      );

      expect(page.messages.single.id, 'message-9');
      expect(page.hasMore, isFalse);
      expect(page.oldestCursor?.id, 'message-9');
    },
  );

  test('skips read receipt upserts when messages are already read', () async {
    var upserts = 0;
    transport = MockClient((request) async {
      if (request.url.path.endsWith('/message_receipts')) {
        if (request.method == 'GET') {
          return _json(request, [
            {'message_id': 'message-1', 'read_at': '2026-11-30T12:00:00Z'},
          ]);
        }
        upserts++;
      }
      return _json(request, []);
    });
    client = SupabaseClient(_baseUrl, _key, httpClient: transport);

    await ChatService(client).markMessagesRead(
      currentUserId: 'current-user',
      messageIds: ['message-1'],
    );
    expect(upserts, 0);
  });

  test(
    'stores personal deletion only in the existing deletion table',
    () async {
      transport = MockClient((request) async {
        expect(request.url.path, '/rest/v1/message_deletions');
        if (request.method == 'GET') return _json(request, []);
        expect(request.method, 'POST');
        expect(request.url.queryParameters['on_conflict'], isNull);
        expect(jsonDecode(request.body), {
          'message_id': 'message-1',
          'user_id': 'current-user',
        });
        return http.Response('', 201, request: request);
      });
      client = SupabaseClient(_baseUrl, _key, httpClient: transport);

      await ChatService(client)
          .deleteMessageForMe(messageId: 'message-1', userId: 'current-user');
    },
  );

  test('duplicate realtime deliveries are displayed only once', () {
    final first = ChatMessage(
      id: 'message-1',
      conversationId: 'conversation-1',
      senderId: 'other-user',
      content: 'مرة واحدة',
      createdAt: DateTime.utc(2026, 11, 30),
      deletedAt: null,
      deliveredAt: null,
      readAt: null,
    );
    final merged = mergeChatMessages([first], [first, first]);
    expect(merged, hasLength(1));
    expect(merged.single.content, 'مرة واحدة');
  });

  test('delivery labels distinguish all send and recipient receipt states', () {
    ChatMessage message(
      ChatSendState state, {
      DateTime? delivered,
      DateTime? read,
    }) => ChatMessage(
      id: 'message-$state',
      conversationId: 'conversation-1',
      senderId: 'current-user',
      content: 'رسالة',
      createdAt: DateTime.utc(2026, 11, 30),
      deletedAt: null,
      deliveredAt: delivered,
      readAt: read,
      sendState: state,
    );

    expect(
      message(ChatSendState.sending).statusLabel(isSender: true),
      'جارٍ الإرسال',
    );
    expect(message(ChatSendState.sent).statusLabel(isSender: true), 'أُرسلت');
    expect(
      message(
        ChatSendState.sent,
        delivered: DateTime.utc(2026, 11, 30),
      ).statusLabel(isSender: true),
      'تم التسليم',
    );
    expect(
      message(
        ChatSendState.sent,
        read: DateTime.utc(2026, 11, 30),
      ).statusLabel(isSender: true),
      'تمت القراءة',
    );
    expect(
      message(ChatSendState.failed).statusLabel(isSender: true),
      'فشل الإرسال',
    );
    expect(
      message(ChatSendState.uncertain).statusLabel(isSender: true),
      'نتيجة الإرسال غير مؤكدة',
    );
    expect(message(ChatSendState.sent).statusLabel(isSender: false), isEmpty);
  });

  test(
    'reconnection synchronizes once and resume performs another sync',
    () async {
      var syncs = 0;
      final handler = ChatRealtimeStatusHandler(
        onConnectionChanged: (_) {},
        synchronize: () async => syncs++,
      );

      handler.handle(RealtimeSubscribeStatus.channelError);
      expect(syncs, 0);
      handler.handle(RealtimeSubscribeStatus.subscribed);
      await Future<void>.delayed(Duration.zero);
      expect(syncs, 1);

      handler.handle(RealtimeSubscribeStatus.subscribed);
      await Future<void>.delayed(Duration.zero);
      expect(syncs, 1);

      handler.handle(RealtimeSubscribeStatus.timedOut);
      handler.handle(RealtimeSubscribeStatus.subscribed);
      await Future<void>.delayed(Duration.zero);
      expect(syncs, 2);

      await handler.onResume();
      expect(syncs, 3);
    },
  );

  test('searches profiles without including the current user', () async {
    transport = MockClient((request) async {
      expect(request.url.path, '/rest/v1/profiles');
      expect(request.url.queryParameters['id'], 'neq.current-user');
      expect(request.url.queryParameters['display_name'], 'ilike.%علي%');
      return _json(request, [
        {'id': 'other-user', 'display_name': 'علي', 'avatar_url': null},
      ]);
    });
    client = SupabaseClient(_baseUrl, _key, httpClient: transport);

    final profiles = await ChatService(client)
        .searchProfiles('current-user', query: 'علي');

    expect(profiles, hasLength(1));
    expect(profiles.single.id, 'other-user');
  });
}
