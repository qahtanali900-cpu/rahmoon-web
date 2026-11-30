import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_service.dart';

class ChatListPage extends StatefulWidget {
  const ChatListPage({super.key, required this.userId, this.client});

  final String userId;
  final SupabaseClient? client;

  @override
  State<ChatListPage> createState() => _ChatListPageState();
}

class _ChatListPageState extends State<ChatListPage> {
  static const _brandColor = Color(0xFF087E70);

  ChatService? _service;
  List<ConversationSummary> _conversations = [];
  bool _loading = true;
  String? _error;
  RealtimeChannel? _membershipChannel;

  @override
  void initState() {
    super.initState();
    try {
      final client = widget.client ?? (Supabase.instance.client);
      _service = ChatService(client);
      unawaited(_load());
    } catch (_) {
      _loading = false;
      _conversations = [];
      _error = null;
    }
  }

  @override
  void dispose() {
    final channel = _membershipChannel;
    if (channel != null) {
      unawaited(_service?.unsubscribe(channel));
    }
    super.dispose();
  }

  Future<void> _load() async {
    final service = _service;
    if (service == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _conversations = [];
          _error = null;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final conversations = await service.loadConversations(widget.userId);
      if (!mounted) return;
      setState(() {
        _conversations = conversations;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل المحادثات. قد تكون صلاحيات RLS تمنع الوصول. تحقق من الاتصال وحاول مجددًا.';
      });
    }
  }

  Future<void> _openNewConversation() async {
    final service = _service;
    if (service == null) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.chat_bubble_outline, color: _brandColor),
          title: const Text('بدء محادثة'),
          content: const Text(
            'خدمة المحادثات وجهات الاتصال غير مفعّلة بعد. لن ننشئ محادثة أو نعرض بيانات غير حقيقية.',
            textAlign: TextAlign.center,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('حسنًا'),
            ),
          ],
        ),
      );
      return;
    }
    final other = await showModalBottomSheet<ChatProfile>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) =>
          _ProfilePicker(service: service, currentUserId: widget.userId),
    );
    if (other == null || !mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Directionality(
        textDirection: TextDirection.rtl,
        child: Center(child: CircularProgressIndicator()),
      ),
    );
    try {
      final conversationId = await service.findOrCreateDirectConversation(
        currentUserId: widget.userId,
        otherUserId: other.id,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ChatPage(
            conversationId: conversationId,
            currentUserId: widget.userId,
            title: other.displayName,
          ),
        ),
      );
      await _load();
    } catch (_) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تعذّر إنشاء المحادثة بسبب بيانات الاتصال أو صلاحيات RLS. لم يتم تجاوز الحماية.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'المحادثات',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        TextField(
          readOnly: true,
          decoration: InputDecoration(
            hintText: 'ابدأ محادثة جديدة',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            fillColor: const Color(0xFFF1F5F3),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
          onTap: _openNewConversation,
        ),
        const SizedBox(height: 20),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                )
              : _conversations.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.forum_outlined,
                        size: 54,
                        color: _brandColor,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'لا توجد محادثات بعد',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'لم يتم ربط خدمة المحادثات بعد. ستظهر محادثاتك هنا عند تفعيلها.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _openNewConversation,
                        icon: const Icon(Icons.add),
                        label: const Text('محادثة جديدة'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    itemCount: _conversations.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 72),
                    itemBuilder: (context, index) {
                      final conversation = _conversations[index];
                      final name =
                          conversation.otherDisplayName ??
                          conversation.title ??
                          'محادثة';
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 5,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: _brandColor,
                          foregroundColor: Colors.white,
                          child: Text(
                            name.runes.isEmpty
                                ? '؟'
                                : String.fromCharCode(name.runes.first),
                          ),
                        ),
                        title: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          _formatConversationTime(conversation.updatedAt),
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 12,
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: () async {
                          await Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => ChatPage(
                                conversationId: conversation.id,
                                currentUserId: widget.userId,
                                title: name,
                              ),
                            ),
                          );
                          await _load();
                        },
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  String _formatConversationTime(DateTime value) {
    final local = value.toLocal();
    final now = DateTime.now();
    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    }
    return '${local.day}/${local.month}/${local.year}';
  }
}

class _ProfilePicker extends StatefulWidget {
  const _ProfilePicker({required this.service, required this.currentUserId});

  final ChatService service;
  final String currentUserId;

  @override
  State<_ProfilePicker> createState() => _ProfilePickerState();
}

class _ProfilePickerState extends State<_ProfilePicker> {
  static const _brandColor = Color(0xFF087E70);
  final _controller = TextEditingController();
  Timer? _debounce;
  List<ChatProfile> _profiles = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search([String query = '']) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profiles = await widget.service.searchProfiles(
        widget.currentUserId,
        query: query,
      );
      if (!mounted) return;
      setState(() {
        _profiles = profiles;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذّر تحميل جهات الاتصال. قد تمنع صلاحيات RLS الوصول إلى قائمة profiles.';
      });
    }
  }

  void _onSearch(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(value));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 12,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'بدء محادثة',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                onChanged: _onSearch,
                decoration: InputDecoration(
                  hintText: 'البحث بالاسم',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: const Color(0xFFF1F5F3),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Center(child: Text(_error!, textAlign: TextAlign.center))
                    : _profiles.isEmpty
                    ? const Center(child: Text('لا توجد نتائج'))
                    : ListView.separated(
                        itemCount: _profiles.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final profile = _profiles[index];
                          final initial = profile.displayName.runes.isEmpty
                              ? '؟'
                              : String.fromCharCode(
                                  profile.displayName.runes.first,
                                );
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: _brandColor,
                              foregroundColor: Colors.white,
                              child: Text(initial),
                            ),
                            title: Text(profile.displayName),
                            onTap: () => Navigator.of(context).pop(profile),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.conversationId,
    required this.currentUserId,
    required this.title,
  });

  final String conversationId;
  final String currentUserId;
  final String title;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  static const _brandColor = Color(0xFF087E70);
  late final ChatService _service;
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final Set<String> _messageIds = {};
  final List<ChatMessage> _messages = [];
  RealtimeChannel? _messageChannel;
  RealtimeChannel? _receiptChannel;
  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasOlder = true;
  bool _connected = false;
  bool _readReceiptUnavailableNotified = false;
  String? _error;
  Future<void>? _syncing;
  late final ChatRealtimeStatusHandler _realtimeStatus;
  late final ChatRealtimeStatusHandler _receiptRealtimeStatus;
  ChatMessage? _olderCursor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_handleScroll);
    _service = ChatService(Supabase.instance.client);
    _realtimeStatus = ChatRealtimeStatusHandler(
      onConnectionChanged: (connected) {
        if (mounted) setState(() => _connected = connected);
      },
      synchronize: () => _syncLatestMessages(),
    );
    _receiptRealtimeStatus = ChatRealtimeStatusHandler(
      onConnectionChanged: (_) {},
      synchronize: () => _syncLatestMessages(),
    );
    _subscribe();
    unawaited(_syncLatestMessages(initial: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final messageChannel = _messageChannel;
    if (messageChannel != null) unawaited(_service.unsubscribe(messageChannel));
    final receiptChannel = _receiptChannel;
    if (receiptChannel != null) unawaited(_service.unsubscribe(receiptChannel));
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _subscribe() {
    if (_messageChannel != null) return;
    _messageChannel = _service.subscribeToMessages(
      conversationId: widget.conversationId,
      onMessage: _onRealtimeMessage,
      onStatus: _onMessageChannelStatus,
    );
    _receiptChannel = _service.subscribeToReceipts(
      conversationId: widget.conversationId,
      onReceipt: _onRealtimeReceipt,
      onStatus: (status, _) => _receiptRealtimeStatus.handle(status),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_realtimeStatus.onResume());
    }
  }

  void _handleScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.pixels <= 80) {
      unawaited(_loadOlderMessages());
    }
  }

  void _onMessageChannelStatus(RealtimeSubscribeStatus status, Object? error) {
    _realtimeStatus.handle(status);
  }

  Future<void> _syncLatestMessages({bool initial = false}) {
    final running = _syncing;
    if (running != null) return running;
    final future = _performLatestSync(initial: initial);
    _syncing = future;
    return future.whenComplete(() {
      if (identical(_syncing, future)) _syncing = null;
    });
  }

  Future<void> _performLatestSync({bool initial = false}) async {
    if (!mounted) return;
    if (initial) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final page = await _service.loadMessagePage(
        widget.conversationId,
        widget.currentUserId,
        limit: 50,
      );
      if (!mounted) return;
      setState(() {
        _mergeMessages(page.messages);
        if (initial || _olderCursor == null) {
          _hasOlder = page.hasMore;
          _olderCursor = page.oldestCursor;
        }
        _loading = false;
        _error = null;
      });
      await _markUnreadIncoming(page.messages);
      if (initial) _scrollToBottom();
    } catch (_) {
      if (!mounted) return;
      if (initial || _messages.isEmpty) {
        setState(() {
          _loading = false;
          _error = 'تعذّر فتح الرسائل. قد تمنع صلاحيات RLS الوصول إلى الرسائل أو الحذف الفردي.';
        });
      }
    }
  }

  void _mergeMessages(List<ChatMessage> incoming) {
    final merged = mergeChatMessages(_messages, incoming);
    _messages
      ..clear()
      ..addAll(merged);
    _messageIds
      ..clear()
      ..addAll(_messages.map((message) => message.id));
  }

  Future<void> _loadOlderMessages() async {
    if (_loadingOlder || !_hasOlder || _olderCursor == null) return;
    setState(() => _loadingOlder = true);
    final oldExtent = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent
        : 0.0;
    try {
      final page = await _service.loadMessagePage(
        widget.conversationId,
        widget.currentUserId,
        limit: 50,
        before: _olderCursor,
      );
      if (!mounted) return;
      setState(() {
        _mergeMessages(page.messages);
        _hasOlder = page.hasMore;
        _olderCursor = page.oldestCursor;
        _loadingOlder = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final difference =
            _scrollController.position.maxScrollExtent - oldExtent;
        _scrollController.jumpTo(
          (_scrollController.position.pixels + difference).clamp(
            0.0,
            _scrollController.position.maxScrollExtent,
          ),
        );
      });
      await _markUnreadIncoming(page.messages);
    } catch (_) {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  void _onRealtimeMessage(Map<String, dynamic> row) {
    final id = row['id']?.toString();
    if (id == null || _messageIds.contains(id)) return;
    if (row['deleted_at'] != null) return;
    final message = ChatMessage(
      id: id,
      conversationId: row['conversation_id'].toString(),
      senderId: row['sender_id'].toString(),
      content: row['content']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(row['created_at']?.toString() ?? '') ??
          DateTime.now(),
      deletedAt: null,
      deliveredAt: null,
      readAt: null,
    );
    if (!mounted) return;
    setState(() {
      _mergeMessages([message]);
    });
    if (message.senderId != widget.currentUserId) {
      unawaited(_markUnreadIncoming([message]));
    }
    _scrollToBottom();
  }

  void _onRealtimeReceipt(Map<String, dynamic> receipt) {
    final messageId = receipt['message_id']?.toString();
    if (messageId == null ||
        receipt['user_id']?.toString() == widget.currentUserId) {
      return;
    }
    final index = _messages.indexWhere((message) => message.id == messageId);
    if (index < 0 || _messages[index].senderId != widget.currentUserId) {
      return;
    }
    final deliveredAt = DateTime.tryParse(
      receipt['delivered_at']?.toString() ?? '',
    );
    final readAt = DateTime.tryParse(receipt['read_at']?.toString() ?? '');
    if (!mounted) return;
    setState(() {
      _messages[index] = _messages[index].copyWith(
        deliveredAt: deliveredAt,
        readAt: readAt,
        sendState: readAt != null
            ? ChatSendState.read
            : deliveredAt != null
            ? ChatSendState.delivered
            : ChatSendState.sent,
      );
    });
  }

  Future<void> _markUnreadIncoming(List<ChatMessage> messages) async {
    final ids = [
      for (final message in messages)
        if (message.senderId != widget.currentUserId && message.readAt == null)
          message.id,
    ];
    if (ids.isEmpty) return;
    try {
      await _service.markMessagesRead(
        currentUserId: widget.currentUserId,
        messageIds: ids,
      );
    } catch (error) {
      if (_readReceiptUnavailableNotified || !mounted) return;
      _readReceiptUnavailableNotified = true;
      debugPrint('Read receipt update failed: ${error.runtimeType}');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تعذّر تحديث إيصال القراءة؛ قد تمنع صلاحيات RLS العملية.',
          ),
        ),
      );
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    _controller.clear();
    final message = ChatMessage(
      id: newChatMessageId(),
      conversationId: widget.conversationId,
      senderId: widget.currentUserId,
      content: text,
      createdAt: DateTime.now(),
      deletedAt: null,
      deliveredAt: null,
      readAt: null,
      sendState: ChatSendState.sending,
    );
    setState(() => _mergeMessages([message]));
    _scrollToBottom();
    await _transmit(message);
  }

  Future<void> _retryMessage(ChatMessage message) async {
    setState(() {
      final index = _messages.indexWhere((item) => item.id == message.id);
      if (index >= 0) {
        _messages[index] = message.copyWith(sendState: ChatSendState.sending);
      }
    });
    await _transmit(message);
  }

  Future<void> _transmit(ChatMessage message) async {
    try {
      final persisted = await _service.sendTextMessage(
        messageId: message.id,
        conversationId: widget.conversationId,
        senderId: widget.currentUserId,
        content: message.content,
      );
      if (!mounted) return;
      setState(() {
        final index = _messages.indexWhere((item) => item.id == persisted.id);
        final current = index < 0 ? null : _messages[index];
        final sent = persisted.copyWith(
          deliveredAt: current?.deliveredAt,
          readAt: current?.readAt,
          sendState: current?.sendState == ChatSendState.read
              ? ChatSendState.read
              : current?.sendState == ChatSendState.delivered
              ? ChatSendState.delivered
              : ChatSendState.sent,
        );
        if (index < 0) {
          _mergeMessages([sent]);
        } else {
          _messages[index] = sent;
        }
      });
      _scrollToBottom();
    } on ChatSendFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        final index = _messages.indexWhere((item) => item.id == message.id);
        if (index >= 0) {
          _messages[index] = message.copyWith(
            sendState: failure.outcomeUncertain
                ? ChatSendState.uncertain
                : ChatSendState.failed,
          );
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            failure.outcomeUncertain
                ? 'نتيجة الإرسال غير مؤكدة. أعد المحاولة للمعرّف نفسه؛ لن تُنشأ نسخة بمعرّف جديد.'
                : 'رفض الخادم إرسال الرسالة. يمكنك مراجعة الصلاحيات ثم إعادة المحاولة.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        final index = _messages.indexWhere((item) => item.id == message.id);
        if (index >= 0) {
          _messages[index] = message.copyWith(sendState: ChatSendState.failed);
        }
      });
    }
  }

  Future<void> _deleteForMe(ChatMessage message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الرسالة من محادثتك؟'),
        content: const Text('سيؤثر هذا على عرض الرسالة في حسابك فقط.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف لدي'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _service.deleteMessageForMe(
        messageId: message.id,
        userId: widget.currentUserId,
      );
      if (!mounted) return;
      setState(() {
        _messages.removeWhere((item) => item.id == message.id);
        _messageIds.remove(message.id);
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تعذّر حذف الرسالة لحسابك. قد تمنع صلاحيات RLS التعديل على message_deletions.',
          ),
        ),
      );
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  String _statusText(ChatMessage message) {
    return message.statusLabel(
      isSender: message.senderId == widget.currentUserId,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          backgroundColor: _brandColor,
          foregroundColor: Colors.white,
          bottom: _connected
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(32),
                  child: Container(
                    width: double.infinity,
                    color: const Color(0xFFFFF3CD),
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: const Text(
                      'الاتصال متقطع — تتم إعادة المحاولة',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF6B5700), fontSize: 12),
                    ),
                  ),
                ),
        ),
        body: Column(
          children: [
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _syncLatestMessages(initial: true),
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _messages.isEmpty
                  ? const Center(
                      child: Text(
                        'لا توجد رسائل بعد',
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                      itemCount: _messages.length + (_loadingOlder ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (_loadingOlder && index == 0) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          );
                        }
                        final message =
                            _messages[index - (_loadingOlder ? 1 : 0)];
                        final mine = message.senderId == widget.currentUserId;
                        final status = _statusText(message);
                        final time = message.createdAt.toLocal();
                        return Align(
                          alignment: mine
                              ? AlignmentDirectional.centerEnd
                              : AlignmentDirectional.centerStart,
                          child: GestureDetector(
                            onLongPress: () => _deleteForMe(message),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: Container(
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  9,
                                  12,
                                  7,
                                ),
                                decoration: BoxDecoration(
                                  color: mine
                                      ? const Color(0xFFDDF3EC)
                                      : Colors.grey.shade200,
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(14),
                                    topRight: const Radius.circular(14),
                                    bottomLeft: Radius.circular(mine ? 14 : 4),
                                    bottomRight: Radius.circular(mine ? 4 : 14),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: Text(
                                        message.content,
                                        textAlign: TextAlign.right,
                                        style: const TextStyle(fontSize: 15),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          [
                                            '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                                            if (mine && status.isNotEmpty)
                                              status,
                                          ].join(' • '),
                                          textDirection: TextDirection.rtl,
                                          style: TextStyle(
                                            color:
                                                message.sendState ==
                                                        ChatSendState.failed ||
                                                    message.sendState ==
                                                        ChatSendState.uncertain
                                                ? Colors.red.shade700
                                                : Colors.grey.shade700,
                                            fontSize: 10,
                                          ),
                                        ),
                                        if (mine &&
                                            (message.sendState ==
                                                    ChatSendState.failed ||
                                                message.sendState ==
                                                    ChatSendState.uncertain))
                                          TextButton(
                                            onPressed: () =>
                                                _retryMessage(message),
                                            style: TextButton.styleFrom(
                                              minimumSize: Size.zero,
                                              padding:
                                                  const EdgeInsetsDirectional.only(
                                                    start: 8,
                                                  ),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            child: const Text('إعادة المحاولة'),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        minLines: 1,
                        maxLines: 4,
                        decoration: InputDecoration(
                          hintText: 'اكتب رسالة',
                          filled: true,
                          fillColor: const Color(0xFFF1F5F3),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _send,
                      style: IconButton.styleFrom(
                        backgroundColor: _brandColor,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
