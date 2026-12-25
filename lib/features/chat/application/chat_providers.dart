import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/chat_repository.dart';
import '../data/chat_realtime_service.dart';
import '../data/chat_image_repository.dart';
import '../domain/chat_models.dart';

final chatRepositoryProvider = Provider<ChatRepository>(
  (_) => SupabaseChatRepository(Supabase.instance.client),
);

final chatRealtimeServiceProvider = Provider<ChatRealtimeService>((ref) {
  final service = SupabaseChatRealtimeService(Supabase.instance.client);
  ref.onDispose(() => service.dispose());
  return service;
});

final chatImagePickerProvider = Provider<ChatImagePicker>(
  (_) => DeviceChatImagePicker(),
);

final chatImageRepositoryProvider = Provider<ChatImageRepository>(
  (_) => ChatImageRepository(
    SupabaseChatImageStorage(Supabase.instance.client),
    currentUserId: () => Supabase.instance.client.auth.currentUser?.id,
  ),
);

final chatInboxProvider = FutureProvider.autoDispose<List<ChatConversation>>(
  (ref) => ref.watch(chatRepositoryProvider).loadInbox(),
);

final chatInboxPageProvider = FutureProvider.autoDispose
    .family<List<ChatConversation>, ChatInboxPageRequest>(
      (ref, request) => ref
          .watch(chatRepositoryProvider)
          .loadInbox(before: request.cursor, limit: request.limit),
    );

final chatRoomProvider = FutureProvider.autoDispose.family<ChatRoom, String>(
  (ref, bookingId) =>
      ref.watch(chatRepositoryProvider).loadRoom(bookingId: bookingId),
);

final chatRoomPageProvider = FutureProvider.autoDispose
    .family<ChatRoom, ChatRoomPageRequest>(
      (ref, request) => ref
          .watch(chatRepositoryProvider)
          .loadRoom(
            bookingId: request.bookingId,
            before: request.cursor,
            limit: request.limit,
          ),
    );
