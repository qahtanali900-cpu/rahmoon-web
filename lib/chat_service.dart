import 'dart:async';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

class ConversationSummary {
  const ConversationSummary({
    required this.id,
    required this.createdBy,
    required this.type,
    required this.updatedAt,
    required this.title,
    this.otherUserId,
    this.otherDisplayName,
  });

  final String id;
  final String createdBy;
  final String type;
  final DateTime updatedAt;
  final String? title;
  final String? otherUserId;
  final String? otherDisplayName;
}

class ChatMessagePage {
  const ChatMessagePage({
    required this.messages,
    required this.hasMore,
    required this.oldestCursor,
  });

  final List<ChatMessage> messages;
  final bool hasMore;
  final ChatMessage? oldestCursor;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.content,
    required this.createdAt,
    required this.deletedAt,
    required this.deliveredAt,
    required this.readAt,
    this.sendState = ChatSendState.sent,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final String content;
  final DateTime createdAt;
  final DateTime? deletedAt;
  final DateTime? deliveredAt;
  final DateTime? readAt;
  final ChatSendState sendState;

  ChatMessage copyWith({
    DateTime? deliveredAt,
    DateTime? readAt,
    ChatSendState? sendState,
  }) => ChatMessage(
    id: id,
    conversationId: conversationId,
    senderId: senderId,
    content: content,
    createdAt: createdAt,
    deletedAt: deletedAt,
    deliveredAt: deliveredAt ?? this.deliveredAt,
    readAt: readAt ?? this.readAt,
    sendState: sendState ?? this.sendState,
  );

  String statusLabel({required bool isSender}) {
    if (!isSender) return '';
    return switch (sendState) {
      ChatSendState.sending => 'جارٍ الإرسال',
      ChatSendState.sent =>
        readAt != null
            ? 'تمت القراءة'
            : deliveredAt != null
            ? 'تم التسليم'
            : 'أُرسلت',
      ChatSendState.delivered => 'تم التسليم',
      ChatSendState.read => 'تمت القراءة',
      ChatSendState.failed => 'فشل الإرسال',
      ChatSendState.uncertain => 'نتيجة الإرسال غير مؤكدة',
    };
  }
}

List<ChatMessage> mergeChatMessages(
  List<ChatMessage> existing,
  Iterable<ChatMessage> updates,
) {
  final byId = {for (final message in existing) message.id: message};
  for (final message in updates) {
    final old = byId[message.id];
    byId[message.id] = old == null
        ? message
        : old.copyWith(
            deliveredAt: message.deliveredAt,
            readAt: message.readAt,
            sendState: message.sendState,
          );
  }
  return byId.values.toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
}

enum ChatSendState { sending, sent, delivered, read, failed, uncertain }

class ChatRealtimeStatusHandler {
  ChatRealtimeStatusHandler({
    required this.onConnectionChanged,
    required this.synchronize,
  });

  final void Function(bool connected) onConnectionChanged;
  final Future<void> Function() synchronize;
  bool connected = false;

  void handle(RealtimeSubscribeStatus status) {
    final next = status == RealtimeSubscribeStatus.subscribed;
    if (next == connected) return;
    connected = next;
    onConnectionChanged(next);
    if (next) unawaited(synchronize());
  }

  Future<void> onResume() => synchronize();
}

class ChatSendFailure implements Exception {
  const ChatSendFailure({
    required this.messageId,
    required this.outcomeUncertain,
  });

  final String messageId;
  final bool outcomeUncertain;
}

String newChatMessageId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

class ChatProfile {
  const ChatProfile({
    required this.id,
    required this.displayName,
    this.avatarUrl,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;
}

class ChatService {
  const ChatService(this._client);

  final SupabaseClient _client;

  Future<List<ConversationSummary>> loadConversations(String userId) async {
    final membershipRows = await _client
        .from('conversation_members')
        .select(
          'conversation_id, conversations(id, conversation_type, title, created_by, updated_at)',
        )
        .eq('user_id', userId)
        .order('joined_at', ascending: false);

    final conversations = <ConversationSummary>[];
    final ids = <String>[];

    for (final row in membershipRows) {
      final conversation = row['conversations'];
      if (conversation is! Map) continue;
      final id = conversation['id']?.toString();
      if (id == null) continue;
      ids.add(id);
      conversations.add(
        ConversationSummary(
          id: id,
          createdBy: conversation['created_by']?.toString() ?? '',
          type: conversation['conversation_type']?.toString() ?? 'direct',
          updatedAt:
              DateTime.tryParse(conversation['updated_at']?.toString() ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0),
          title: conversation['title']?.toString(),
        ),
      );
    }

    if (ids.isEmpty) return conversations;

    final memberRows = await _client
        .from('conversation_members')
        .select('conversation_id, user_id')
        .inFilter('conversation_id', ids);

    final otherByConversation = <String, String>{};
    for (final row in memberRows) {
      final conversationId = row['conversation_id']?.toString();
      final memberId = row['user_id']?.toString();
      if (conversationId != null &&
          memberId != null &&
          memberId != userId &&
          !otherByConversation.containsKey(conversationId)) {
        otherByConversation[conversationId] = memberId;
      }
    }

    final otherIds = otherByConversation.values.toSet().toList();
    final profileRows = otherIds.isEmpty
        ? const <Map<String, dynamic>>[]
        : await _client
              .from('profiles')
              .select('id, display_name, avatar_url')
              .inFilter('id', otherIds);
    final profilesById = <String, ChatProfile>{};
    for (final row in profileRows) {
      final id = row['id']?.toString();
      if (id == null) continue;
      profilesById[id] = ChatProfile(
        id: id,
        displayName: row['display_name']?.toString().trim().isNotEmpty == true
            ? row['display_name'].toString().trim()
            : 'مستخدم',
        avatarUrl: row['avatar_url']?.toString(),
      );
    }

    return [
      for (final conversation in conversations)
        ConversationSummary(
          id: conversation.id,
          createdBy: conversation.createdBy,
          type: conversation.type,
          updatedAt: conversation.updatedAt,
          title: conversation.title,
          otherUserId: otherByConversation[conversation.id],
          otherDisplayName:
              profilesById[otherByConversation[conversation.id]]?.displayName ??
              conversation.title,
        ),
    ];
  }

  Future<List<ChatProfile>> searchProfiles(
    String userId, {
    String query = '',
  }) async {
    var request = _client
        .from('profiles')
        .select('id, display_name, avatar_url')
        .neq('id', userId);
    if (query.trim().isNotEmpty) {
      request = request.ilike('display_name', '%${query.trim()}%');
    }
    final rows = await request.limit(30);
    return [
      for (final row in rows)
        ChatProfile(
          id: row['id'].toString(),
          displayName: row['display_name']?.toString().trim().isNotEmpty == true
              ? row['display_name'].toString().trim()
              : 'مستخدم',
          avatarUrl: row['avatar_url']?.toString(),
        ),
    ];
  }

  Future<String> findOrCreateDirectConversation({
    required String currentUserId,
    required String otherUserId,
  }) async {
    final memberships = await _client
        .from('conversation_members')
        .select('conversation_id, conversations!inner(conversation_type)')
        .eq('user_id', currentUserId);

    final directIds = <String>[
      for (final row in memberships)
        if ((row['conversations'] as Map?)?['conversation_type'] == 'direct')
          row['conversation_id'].toString(),
    ];

    if (directIds.isNotEmpty) {
      final sharedMemberships = await _client
          .from('conversation_members')
          .select('conversation_id')
          .eq('user_id', otherUserId)
          .inFilter('conversation_id', directIds);
      if (sharedMemberships.isNotEmpty) {
        return sharedMemberships.first['conversation_id'].toString();
      }
    }

    final conversation = await _client
        .from('conversations')
        .insert({'conversation_type': 'direct', 'created_by': currentUserId})
        .select('id')
        .single();
    final conversationId = conversation['id'].toString();

    await _client.from('conversation_members').upsert([
      {
        'conversation_id': conversationId,
        'user_id': currentUserId,
        'role': 'owner',
      },
      {
        'conversation_id': conversationId,
        'user_id': otherUserId,
        'role': 'member',
      },
    ], onConflict: 'conversation_id,user_id');
    return conversationId;
  }

  Future<List<ChatMessage>> loadMessages(
    String conversationId,
    String currentUserId, {
    int limit = 100,
    ChatMessage? before,
  }) async => (await loadMessagePage(
    conversationId,
    currentUserId,
    limit: limit,
    before: before,
  )).messages;

  Future<ChatMessagePage> loadMessagePage(
    String conversationId,
    String currentUserId, {
    int limit = 100,
    ChatMessage? before,
  }) async {
    var query = _client
        .from('messages')
        .select('''
id, conversation_id, sender_id, content, created_at, deleted_at
''')
        .eq('conversation_id', conversationId)
        .isFilter('deleted_at', null);
    if (before != null) {
      final timestamp = before.createdAt.toUtc().toIso8601String();
      query = query.or(
        'created_at.lt.$timestamp,and(created_at.eq.$timestamp,id.lt.${before.id})',
      );
    }
    final rows = await query
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(limit);

    final ids = [for (final row in rows) row['id'].toString()];
    if (ids.isEmpty) {
      return const ChatMessagePage(
        messages: [],
        hasMore: false,
        oldestCursor: null,
      );
    }

    final outgoingIds = [
      for (final row in rows)
        if (row['sender_id'] == currentUserId) row['id'].toString(),
    ];
    final receiptRows = outgoingIds.isEmpty
        ? const <Map<String, dynamic>>[]
        : await _client
              .from('message_receipts')
              .select('message_id, user_id, delivered_at, read_at')
              .inFilter('message_id', outgoingIds)
              .neq('user_id', currentUserId);

    final receiptsByMessage = <String, List<Map<String, dynamic>>>{};
    for (final row in receiptRows) {
      if (row['user_id'] == currentUserId) continue;
      final messageId = row['message_id'].toString();
      receiptsByMessage.putIfAbsent(messageId, () => []).add(row);
    }

    final deletedRows = await _client
        .from('message_deletions')
        .select('message_id')
        .eq('user_id', currentUserId)
        .inFilter('message_id', ids);
    final deletedForUser = {
      for (final row in deletedRows) row['message_id'].toString(),
    };

    final result = <ChatMessage>[
      for (final row in rows)
        if (!deletedForUser.contains(row['id'].toString()))
          () {
            final messageId = row['id'].toString();
            final receipts = receiptsByMessage[messageId] ?? const [];
            Map<String, dynamic>? receipt;
            for (final candidate in receipts) {
              if (candidate['read_at'] != null) {
                receipt = candidate;
                break;
              }
              receipt ??= candidate;
            }
            return ChatMessage(
              id: messageId,
              conversationId: row['conversation_id'].toString(),
              senderId: row['sender_id'].toString(),
              content: row['content']?.toString() ?? '',
              createdAt:
                  DateTime.tryParse(row['created_at'].toString()) ??
                  DateTime.now(),
              deletedAt: row['deleted_at'] == null
                  ? null
                  : DateTime.tryParse(row['deleted_at'].toString()),
              deliveredAt: receipt == null
                  ? null
                  : DateTime.tryParse(receipt['delivered_at'].toString()),
              readAt: receipt == null
                  ? null
                  : receipt['read_at'] == null
                  ? null
                  : DateTime.tryParse(receipt['read_at'].toString()),
            );
          }(),
    ];
    final orderedMessages = result.reversed.toList(growable: false);
    return ChatMessagePage(
      messages: orderedMessages,
      hasMore: rows.length == limit,
      oldestCursor: _messageFromRow(rows.last),
    );
  }

  Future<ChatMessage> sendTextMessage({
    required String messageId,
    required String conversationId,
    required String senderId,
    required String content,
  }) async {
    try {
      final row = await _client
          .from('messages')
          .insert({
            'id': messageId,
            'conversation_id': conversationId,
            'sender_id': senderId,
            'message_type': 'text',
            'content': content,
          })
          .select(
            'id, conversation_id, sender_id, content, created_at, deleted_at',
          )
          .single();
      return _messageFromRow(row);
    } catch (error) {
      try {
        final existing = await _client
            .from('messages')
            .select(
              'id, conversation_id, sender_id, content, created_at, deleted_at',
            )
            .eq('id', messageId)
            .maybeSingle();
        if (existing != null) return _messageFromRow(existing);
      } catch (_) {
        // A denied or unavailable lookup leaves the same stable ID safe to
        // retry, but does not prove whether the original insert persisted.
      }
      final code = error is PostgrestException ? error.code : null;
      final definitivelyRejected =
          code != null &&
          (code == '42501' ||
              code.startsWith('22') ||
              (code.startsWith('23') && code != '23505'));
      throw ChatSendFailure(
        messageId: messageId,
        outcomeUncertain: !definitivelyRejected,
      );
    }
  }

  Future<void> markMessagesRead({
    required String currentUserId,
    required List<String> messageIds,
  }) async {
    if (messageIds.isEmpty) return;

    final existingRows = await _client
        .from('message_receipts')
        .select('message_id, read_at')
        .eq('user_id', currentUserId)
        .inFilter('message_id', messageIds);
    final readIds = {
      for (final row in existingRows)
        if (row['read_at'] != null) row['message_id'].toString(),
    };
    final unreadIds = messageIds.where((id) => !readIds.contains(id)).toList();
    if (unreadIds.isEmpty) return;

    final now = DateTime.now().toUtc().toIso8601String();
    await _client.from('message_receipts').upsert([
      for (final messageId in unreadIds)
        {
          'message_id': messageId,
          'user_id': currentUserId,
          'delivered_at': now,
          'read_at': now,
        },
    ], onConflict: 'message_id,user_id');
  }

  Future<void> deleteMessageForMe({
    required String messageId,
    required String userId,
  }) async {
    final existing = await _client
        .from('message_deletions')
        .select('message_id')
        .eq('message_id', messageId)
        .eq('user_id', userId)
        .maybeSingle();
    if (existing != null) return;
    await _client.from('message_deletions').insert({
      'message_id': messageId,
      'user_id': userId,
    });
  }

  ChatMessage _messageFromRow(Map<String, dynamic> row) => ChatMessage(
    id: row['id'].toString(),
    conversationId: row['conversation_id'].toString(),
    senderId: row['sender_id'].toString(),
    content: row['content']?.toString() ?? '',
    createdAt:
        DateTime.tryParse(row['created_at']?.toString() ?? '') ??
        DateTime.now(),
    deletedAt: row['deleted_at'] == null
        ? null
        : DateTime.tryParse(row['deleted_at'].toString()),
    deliveredAt: null,
    readAt: null,
  );

  RealtimeChannel subscribeToMessages({
    required String conversationId,
    required void Function(Map<String, dynamic> message) onMessage,
    void Function(RealtimeSubscribeStatus status, Object? error)? onStatus,
  }) {
    final channel = _client.channel('rahmoon-messages-$conversationId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (payload) => onMessage(payload.newRecord),
        )
        .subscribe((status, error) => onStatus?.call(status, error));
    return channel;
  }

  RealtimeChannel subscribeToReceipts({
    required String conversationId,
    required void Function(Map<String, dynamic> receipt) onReceipt,
    void Function(RealtimeSubscribeStatus status, Object? error)? onStatus,
  }) {
    final channel = _client.channel('rahmoon-message-receipts-$conversationId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'message_receipts',
          callback: (payload) => onReceipt(payload.newRecord),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'message_receipts',
          callback: (payload) => onReceipt(payload.newRecord),
        )
        .subscribe((status, error) => onStatus?.call(status, error));
    return channel;
  }

  Future<void> unsubscribe(RealtimeChannel channel) async {
    await _client.removeChannel(channel);
  }
}
