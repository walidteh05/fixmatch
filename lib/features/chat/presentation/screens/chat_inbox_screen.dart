import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../customer/presentation/widgets/customer_navigation_bar.dart';
import '../../../technician/presentation/widgets/technician_bottom_navigation.dart';
import '../../application/chat_providers.dart';
import '../../data/chat_realtime_service.dart';
import '../../domain/chat_models.dart';

enum ChatInboxRole { customer, technician }

class ChatInboxScreen extends ConsumerStatefulWidget {
  const ChatInboxScreen({
    required this.role,
    required this.onOpenChat,
    this.onNavigateHome,
    this.onNavigateJobs,
    this.onNavigateProfile,
    super.key,
  });

  final ChatInboxRole role;
  final ValueChanged<String> onOpenChat;
  final VoidCallback? onNavigateHome;
  final VoidCallback? onNavigateJobs;
  final VoidCallback? onNavigateProfile;

  @override
  ConsumerState<ChatInboxScreen> createState() => _ChatInboxScreenState();
}

class _ChatInboxScreenState extends ConsumerState<ChatInboxScreen>
    with WidgetsBindingObserver {
  static const _pageSize = 20;
  static const _activeStatuses = {
    'pending',
    'awaiting_quote',
    'quote_sent',
    'accepted',
    'in_progress',
  };
  static const _endedStatuses = {'completed', 'cancelled', 'rejected'};

  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final List<ChatConversation> _additionalItems = [];
  List<ChatConversation>? _realtimeFirstPage;
  ChatRealtimeSubscription? _realtimeSubscription;
  ChatRealtimeSubscription? _bookingStatusSubscription;
  Timer? _realtimeRetryTimer;
  int _realtimeRetryAttempt = 0;
  bool _realtimeSubscriptionConfigured = false;
  int _realtimeSubscriptionGeneration = 0;
  String _query = '';
  _InboxFilter _filter = _InboxFilter.all;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _hasLoadedAdditionalPage = false;
  Object? _paginationError;
  int _paginationGeneration = 0;
  bool _isForeground = true;
  bool _realtimeRefreshInFlight = false;
  bool _realtimeRefreshQueued = false;
  bool _bookingBroadcastRefreshQueued = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_onScroll);
    _ensureRealtimeSubscription();
    _ensureBookingStatusSubscription();
  }

  void _ensureBookingStatusSubscription() {
    if (_bookingStatusSubscription != null) return;
    _bookingStatusSubscription = ref
        .read(chatRealtimeServiceProvider)
        .subscribeBookingStatus(
          // The broadcast is only an invalidation signal. The inbox RPC
          // remains the source of truth for status, unread count and preview.
          onChange: (_) => _refreshFromRealtime(bookingStatusBroadcast: true),
          onConnection: (connected) {
            if (connected) _refreshFromRealtime();
          },
        );
  }

  void _ensureRealtimeSubscription() {
    if (_realtimeSubscriptionConfigured) return;
    _realtimeSubscriptionConfigured = true;
    final generation = ++_realtimeSubscriptionGeneration;
    final previousSubscription = _realtimeSubscription;
    if (previousSubscription != null) {
      unawaited(previousSubscription.close());
    }
    _realtimeSubscription = ref
        .read(chatRealtimeServiceProvider)
        .subscribeInbox(
          onChange: (_) => _refreshFromRealtime(),
          onConnection: (connected) {
            if (!mounted || generation != _realtimeSubscriptionGeneration) {
              return;
            }
            if (connected) {
              _realtimeRetryTimer?.cancel();
              _realtimeRetryTimer = null;
              _realtimeRetryAttempt = 0;
              _realtimeSubscriptionConfigured = true;
              _refreshFromRealtime();
            } else {
              _realtimeSubscriptionConfigured = false;
              _scheduleRealtimeRetry(generation);
            }
          },
        );
  }

  void _scheduleRealtimeRetry(int failedGeneration) {
    if (!_isForeground || _realtimeRetryAttempt >= 3) return;
    _realtimeRetryTimer?.cancel();
    final delay = Duration(seconds: 1 << _realtimeRetryAttempt++);
    _realtimeRetryTimer = Timer(delay, () {
      if (!mounted ||
          !_isForeground ||
          _realtimeSubscriptionConfigured ||
          failedGeneration != _realtimeSubscriptionGeneration) {
        return;
      }
      _ensureRealtimeSubscription();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeSubscriptionGeneration++;
    _realtimeRetryTimer?.cancel();
    final subscription = _realtimeSubscription;
    if (subscription != null) unawaited(subscription.close());
    final bookingStatusSubscription = _bookingStatusSubscription;
    if (bookingStatusSubscription != null) {
      unawaited(bookingStatusSubscription.close());
    }
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_isForeground == foreground) return;
    _isForeground = foreground;
    if (foreground) {
      _ensureRealtimeSubscription();
      _ensureBookingStatusSubscription();
      _refreshFromRealtime();
    }
  }

  void _refreshFromRealtime({bool bookingStatusBroadcast = false}) {
    if (!_isForeground || !mounted) return;
    if (_realtimeRefreshInFlight) {
      _realtimeRefreshQueued = true;
      _bookingBroadcastRefreshQueued =
          _bookingBroadcastRefreshQueued || bookingStatusBroadcast;
      if (bookingStatusBroadcast && kDebugMode) {
        debugPrint('[BookingBroadcast] inbox refresh queued');
      }
      return;
    }
    unawaited(
      _loadRealtimeFirstPage(bookingStatusBroadcast: bookingStatusBroadcast),
    );
  }

  Future<void> _loadRealtimeFirstPage({
    bool bookingStatusBroadcast = false,
  }) async {
    _realtimeRefreshInFlight = true;
    do {
      _realtimeRefreshQueued = false;
      final logBookingStatusRefresh =
          bookingStatusBroadcast || _bookingBroadcastRefreshQueued;
      _bookingBroadcastRefreshQueued = false;
      try {
        if (logBookingStatusRefresh && kDebugMode) {
          debugPrint('[BookingBroadcast] inbox refresh started');
        }
        final page = await ref.read(chatRepositoryProvider).loadInbox();
        if (mounted) setState(() => _realtimeFirstPage = page);
        if (logBookingStatusRefresh && kDebugMode) {
          debugPrint('[BookingBroadcast] inbox refresh completed');
        }
      } catch (error) {
        if (logBookingStatusRefresh && kDebugMode) {
          debugPrint(
            '[BookingBroadcast] inbox refresh failed type=${error.runtimeType}',
          );
        }
        // Preserve the last known list; manual refresh can retry.
      }
    } while (_realtimeRefreshQueued && mounted && _isForeground);
    _realtimeRefreshInFlight = false;
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 360) {
      _requestNextPage();
    }
  }

  List<ChatConversation> _merge(List<ChatConversation> firstPage) {
    final merged = <String, ChatConversation>{
      for (final item in _additionalItems) item.conversationId: item,
      for (final item in firstPage) item.conversationId: item,
      for (final item in _realtimeFirstPage ?? const <ChatConversation>[])
        item.conversationId: item,
    };
    final items = merged.values.toList();
    items.sort((a, b) {
      final aTime = a.lastMessageAt;
      final bTime = b.lastMessageAt;
      if (aTime == null) return bTime == null ? 0 : 1;
      if (bTime == null) return -1;
      final byTime = bTime.compareTo(aTime);
      return byTime == 0
          ? b.conversationId.compareTo(a.conversationId)
          : byTime;
    });
    return items;
  }

  List<ChatConversation> _filterItems(List<ChatConversation> items) {
    final query = _query.trim().toLowerCase();
    return items
        .where((item) {
          final matchesStatus = switch (_filter) {
            _InboxFilter.all => true,
            _InboxFilter.active => _activeStatuses.contains(item.bookingStatus),
            _InboxFilter.ended => _endedStatuses.contains(item.bookingStatus),
          };
          if (!matchesStatus) return false;
          if (query.isEmpty) return true;
          return item.counterpartDisplayName?.toLowerCase().contains(query) ==
                  true ||
              item.serviceCategory.toLowerCase().contains(query) ||
              item.bookingShortCode.toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  void _requestNextPage() {
    if (_loadingMore || !_canLoadMore || !mounted) return;
    final firstPage =
        _realtimeFirstPage ??
        ref.read(chatInboxProvider).asData?.value ??
        const <ChatConversation>[];
    final allItems = _merge(firstPage);
    if (allItems.isEmpty) return;
    final last = allItems.last;
    final timestamp = last.lastMessageAt;
    if (timestamp == null) return;

    _loadingMore = true;
    _paginationError = null;
    final generation = _paginationGeneration;
    final cursor = ChatPageCursor(at: timestamp, itemId: last.conversationId);
    ref
        .read(chatRepositoryProvider)
        .loadInbox(before: cursor, limit: _pageSize)
        .then((page) {
          if (!mounted || generation != _paginationGeneration) return;
          final known = allItems.map((item) => item.conversationId).toSet();
          final unique = page
              .where((item) => known.add(item.conversationId))
              .toList(growable: false);
          setState(() {
            _additionalItems.addAll(unique);
            _hasMore = page.length >= _pageSize;
            _hasLoadedAdditionalPage = true;
            _loadingMore = false;
          });
        })
        .catchError((Object error) {
          if (!mounted || generation != _paginationGeneration) return;
          setState(() {
            _paginationError = error;
            _loadingMore = false;
          });
        });
  }

  bool get _canLoadMore => _hasLoadedAdditionalPage
      ? _hasMore
      : (_realtimeFirstPage?.length ??
                ref.read(chatInboxProvider).asData?.value.length ??
                0) >=
            _pageSize;

  Future<void> _refresh() async {
    _paginationGeneration++;
    setState(() {
      _additionalItems.clear();
      _hasLoadedAdditionalPage = false;
      _hasMore = true;
      _loadingMore = false;
      _paginationError = null;
      _realtimeFirstPage = null;
    });
    ref.invalidate(chatInboxProvider);
    await ref.read(chatInboxProvider.future);
  }

  void _refineUntilComplete() {
    if ((_query.trim().isNotEmpty || _filter != _InboxFilter.all) &&
        _canLoadMore &&
        !_loadingMore &&
        _paginationError == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _requestNextPage();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(chatInboxProvider);
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        bottom: false,
        child: inbox.when(
          loading: () => _realtimeFirstPage == null
              ? const _InboxSkeleton()
              : _buildInbox(_realtimeFirstPage!),
          error: (error, _) => _realtimeFirstPage == null
              ? _InboxError(onRetry: () => ref.invalidate(chatInboxProvider))
              : _buildInbox(_realtimeFirstPage!),
          data: _buildInbox,
        ),
      ),
      bottomNavigationBar: _bottomNavigation(),
    );
  }

  Widget _buildInbox(List<ChatConversation> firstPage) {
    final allItems = _merge(firstPage);
    final visibleItems = _filterItems(allItems);
    final effectiveFirstPageLength =
        _realtimeFirstPage?.length ?? firstPage.length;
    final hasMore = _hasLoadedAdditionalPage
        ? _hasMore
        : effectiveFirstPageLength >= _pageSize;
    if ((_query.trim().isNotEmpty || _filter != _InboxFilter.all) && hasMore) {
      _refineUntilComplete();
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      child: CustomScrollView(
        key: const PageStorageKey<String>('chatInboxScroll'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          const SliverToBoxAdapter(child: _InboxHeader()),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: _SearchField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: _FilterBar(
              selected: _filter,
              onSelected: (filter) => setState(() => _filter = filter),
            ),
          ),
          if (visibleItems.isEmpty && hasMore)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              ),
            )
          else if (visibleItems.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _InboxEmpty(
                isSearching: _query.trim().isNotEmpty,
                isFiltered: _filter != _InboxFilter.all,
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              sliver: SliverList.separated(
                itemCount: visibleItems.length + (_loadingMore ? 1 : 0),
                separatorBuilder: (context, index) =>
                    const Divider(height: 1, indent: 86),
                itemBuilder: (context, index) {
                  if (index >= visibleItems.length) {
                    return const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final item = visibleItems[index];
                  return _ConversationTile(
                    conversation: item,
                    onTap: () => widget.onOpenChat(item.bookingId),
                  );
                },
              ),
            ),
          if (_paginationError != null)
            SliverToBoxAdapter(
              child: TextButton.icon(
                onPressed: _requestNextPage,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('โหลดรายการเพิ่มเติมอีกครั้ง'),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
        ],
      ),
    );
  }

  Widget _bottomNavigation() {
    if (widget.role == ChatInboxRole.customer) {
      return const CustomerNavigationBar(selectedIndex: 3);
    }
    return TechnicianBottomNavigation(
      selected: TechnicianBottomNavTab.messages,
      onHome: widget.onNavigateHome ?? () {},
      onJobs: widget.onNavigateJobs ?? () {},
      onMessages: () {},
      onProfile: widget.onNavigateProfile ?? () {},
    );
  }
}

enum _InboxFilter { all, active, ended }

class _InboxHeader extends StatelessWidget {
  const _InboxHeader();

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0, 0.76, 1],
        colors: [Color(0xFFEAF4FF), Color(0xFFF8FBFF), AppColors.surface],
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 18, 22),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'ข้อความ',
              key: const ValueKey('chat-inbox-title'),
              style: AppTextStyles.headingLarge.copyWith(
                color: AppColors.customerNavy,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const _FixMatchBranding(),
        ],
      ),
    ),
  );
}

class _FixMatchBranding extends StatelessWidget {
  const _FixMatchBranding();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: AppColors.brand,
          borderRadius: BorderRadius.circular(9),
        ),
        child: const Icon(
          Icons.handyman_rounded,
          color: AppColors.surface,
          size: 20,
        ),
      ),
      const SizedBox(width: 7),
      Text(
        'FixMatch',
        style: AppTextStyles.bodyMedium.copyWith(
          color: AppColors.customerNavy,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: 'ค้นหาข้อความ',
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'ล้างการค้นหา',
              onPressed: () {
                controller.clear();
                onChanged('');
              },
              icon: const Icon(Icons.close_rounded),
            ),
      filled: true,
      fillColor: const Color(0xFFF0F4F8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: AppColors.brand, width: 1.5),
      ),
    ),
  );
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onSelected});
  final _InboxFilter selected;
  final ValueChanged<_InboxFilter> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
    child: Row(
      children: [
        _FilterChip(
          label: 'ทั้งหมด',
          selected: selected == _InboxFilter.all,
          key: const ValueKey('chatInboxFilterAll'),
          onTap: () => onSelected(_InboxFilter.all),
        ),
        const SizedBox(width: 8),
        _FilterChip(
          label: 'กำลังดำเนินการ',
          selected: selected == _InboxFilter.active,
          key: const ValueKey('chatInboxFilterActive'),
          onTap: () => onSelected(_InboxFilter.active),
        ),
        const SizedBox(width: 8),
        _FilterChip(
          label: 'สิ้นสุดแล้ว',
          selected: selected == _InboxFilter.ended,
          key: const ValueKey('chatInboxFilterEnded'),
          onTap: () => onSelected(_InboxFilter.ended),
        ),
      ],
    ),
  );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Flexible(
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.brandSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.brand : AppColors.border,
          ),
        ),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? AppColors.brandHover : AppColors.textSecondary,
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    ),
  );
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({required this.conversation, required this.onTap});
  final ChatConversation conversation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unread = conversation.unreadCount > 0;
    final ended = const {
      'completed',
      'cancelled',
      'rejected',
    }.contains(conversation.bookingStatus);
    final displayName = conversation.counterpartDisplayName?.trim();
    final initial = displayName == null || displayName.isEmpty
        ? null
        : displayName.characters.first.toUpperCase();
    final subtitle =
        '${conversation.serviceCategory} • '
        '#${conversation.bookingShortCode}';
    final preview = switch (conversation.lastMessageType) {
      ChatMessageType.image => 'รูปภาพ',
      ChatMessageType.quotation => 'ใบเสนอราคา',
      _ => conversation.lastMessagePreview ?? '',
    };

    return Semantics(
      button: true,
      label: [
        displayName?.isNotEmpty == true ? displayName! : 'คู่สนทนา',
        subtitle,
        preview,
        if (unread) 'ยังไม่อ่าน ${conversation.unreadCount} ข้อความ',
      ].join(', '),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ConversationAvatar(initial: initial),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  displayName?.isNotEmpty == true
                                      ? displayName!
                                      : 'ไม่ระบุชื่อ',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppColors.customerNavy,
                                    fontSize: 16,
                                    fontWeight: unread
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (ended) ...[
                                const SizedBox(width: 5),
                                const Icon(
                                  Icons.lock_outline_rounded,
                                  size: 14,
                                  color: AppColors.textTertiary,
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatMessageTime(conversation.lastMessageAt),
                          maxLines: 1,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (conversation.lastMessageType ==
                                ChatMessageType.image ||
                            conversation.lastMessageType ==
                                ChatMessageType.quotation) ...[
                          Icon(
                            conversation.lastMessageType ==
                                    ChatMessageType.image
                                ? Icons.image_outlined
                                : Icons.receipt_long_outlined,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: unread
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                              fontSize: 14,
                              fontWeight: unread
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (unread) ...[
                          const SizedBox(width: 8),
                          _UnreadBadge(count: conversation.unreadCount),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConversationAvatar extends StatelessWidget {
  const _ConversationAvatar({required this.initial});
  final String? initial;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 32,
    backgroundColor: const Color(0xFFDCEBFF),
    foregroundColor: AppColors.customerNavy,
    child: initial == null
        ? const Icon(Icons.person_outline_rounded, size: 30)
        : Text(
            initial!,
            maxLines: 1,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
  );
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: const BoxDecoration(
      color: AppColors.brand,
      shape: BoxShape.circle,
    ),
    alignment: Alignment.center,
    child: Text(
      count > 99 ? '99+' : '$count',
      style: const TextStyle(
        color: AppColors.surface,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _InboxEmpty extends StatelessWidget {
  const _InboxEmpty({required this.isSearching, required this.isFiltered});
  final bool isSearching;
  final bool isFiltered;

  @override
  Widget build(BuildContext context) {
    final noResults = isSearching || isFiltered;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              noResults ? Icons.search_off_rounded : Icons.forum_outlined,
              size: 46,
              color: AppColors.brand.withValues(alpha: 0.42),
            ),
            const SizedBox(height: 12),
            Text(
              noResults ? 'ไม่พบข้อความที่ค้นหา' : 'ยังไม่มีข้อความ',
              style: AppTextStyles.headingSmall.copyWith(
                color: AppColors.customerNavy,
              ),
            ),
            if (!noResults) ...[
              const SizedBox(height: 4),
              const Text(
                'บทสนทนาของคุณจะแสดงที่นี่',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InboxSkeleton extends StatelessWidget {
  const _InboxSkeleton();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const _InboxHeader(),
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: _SkeletonBlock(height: 54, radius: 18),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: Row(
          children: [
            Expanded(child: _SkeletonBlock(height: 36, radius: 20)),
            SizedBox(width: 8),
            Expanded(child: _SkeletonBlock(height: 36, radius: 20)),
            SizedBox(width: 8),
            Expanded(child: _SkeletonBlock(height: 36, radius: 20)),
          ],
        ),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: 5,
          itemBuilder: (context, index) => const Padding(
            padding: EdgeInsets.fromLTRB(24, 15, 24, 15),
            child: Row(
              children: [
                CircleAvatar(radius: 32, backgroundColor: Color(0xFFEFF3F7)),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SkeletonBlock(height: 16, radius: 6, width: 150),
                      SizedBox(height: 8),
                      _SkeletonBlock(height: 13, radius: 6, width: 190),
                      SizedBox(height: 8),
                      _SkeletonBlock(height: 13, radius: 6, width: 130),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({
    required this.height,
    required this.radius,
    this.width,
  });
  final double height;
  final double radius;
  final double? width;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: const Color(0xFFEEF2F6),
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

class _InboxError extends StatelessWidget {
  const _InboxError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const _InboxHeader(),
      const Spacer(),
      const Icon(
        Icons.cloud_off_outlined,
        size: 44,
        color: AppColors.textTertiary,
      ),
      const SizedBox(height: 12),
      const Text('โหลดข้อความไม่สำเร็จ'),
      const SizedBox(height: 8),
      TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('ลองอีกครั้ง'),
      ),
    ],
  );
}

String _formatMessageTime(DateTime? value) {
  if (value == null) return '';
  final date = value.toLocal();
  final now = DateTime.now();
  if (date.year == now.year && date.month == now.month && date.day == now.day) {
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  if (date.year == yesterday.year &&
      date.month == yesterday.month &&
      date.day == yesterday.day) {
    return 'เมื่อวาน';
  }
  return '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/'
      '${date.year}';
}
