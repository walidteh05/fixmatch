import '../../quotation/domain/booking_quotation.dart';
import '../../quotation/domain/booking_additional_cost.dart';

enum ChatMessageType {
  text('text'),
  image('image'),
  quotation('quotation'),
  additionalCost('additional_cost');

  const ChatMessageType(this.databaseValue);
  final String databaseValue;

  static ChatMessageType fromDatabase(Object? value) => switch (value) {
    'text' => text,
    'image' => image,
    'quotation' => quotation,
    'additional_cost' => additionalCost,
    _ => throw FormatException('Unknown chat message type: $value'),
  };
}

enum ChatDeliveryStatus {
  pending('pending'),
  sent('sent');

  const ChatDeliveryStatus(this.databaseValue);
  final String databaseValue;

  static ChatDeliveryStatus fromDatabase(Object? value) => switch (value) {
    'pending' => pending,
    'sent' => sent,
    _ => throw FormatException('Unknown chat delivery status: $value'),
  };
}

enum ChatUploadStatus {
  pending('pending'),
  uploaded('uploaded');

  const ChatUploadStatus(this.databaseValue);
  final String databaseValue;

  static ChatUploadStatus fromDatabase(Object? value) => switch (value) {
    'pending' => pending,
    'uploaded' => uploaded,
    _ => throw FormatException('Unknown chat upload status: $value'),
  };
}

class ChatReadState {
  const ChatReadState({
    required this.lastReadAt,
    required this.lastReadMessageId,
  });

  final DateTime? lastReadAt;
  final String? lastReadMessageId;

  factory ChatReadState.fromRpc(Object? value) {
    final row = _asMap(value, 'read state');
    return ChatReadState(
      lastReadAt: _optionalDate(row, 'last_read_at'),
      lastReadMessageId: _optionalString(row, 'last_read_message_id'),
    );
  }

  factory ChatReadState.fromInboxRow(Map<String, dynamic> row) => ChatReadState(
    lastReadAt: _optionalDate(row, 'other_read_at'),
    lastReadMessageId: _optionalString(row, 'other_read_message_id'),
  );
}

class ChatAttachment {
  const ChatAttachment({
    required this.objectPath,
    required this.contentType,
    this.fileSizeBytes,
  });

  final String objectPath;
  final String contentType;
  final int? fileSizeBytes;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.isMine,
    required this.type,
    required this.deliveryStatus,
    required this.sentAt,
    this.conversationId,
    this.body,
    this.attachment,
    this.quotation,
    this.additionalCost,
  });

  final String id;
  final String? conversationId;
  final bool isMine;
  final ChatMessageType type;
  final ChatDeliveryStatus deliveryStatus;
  final DateTime? sentAt;
  final String? body;
  final ChatAttachment? attachment;
  final BookingQuotation? quotation;
  final BookingAdditionalCost? additionalCost;

  factory ChatMessage.fromRoomRow(Object? value) {
    final row = _asMap(value, 'message');
    final rawPath = _optionalString(row, 'attachment_path');
    final rawContentType = _optionalString(row, 'attachment_content_type');
    if ((rawPath == null) != (rawContentType == null)) {
      throw const FormatException('Chat attachment fields are incomplete.');
    }
    final type = ChatMessageType.fromDatabase(row['message_type']);
    final body = _optionalString(row, 'body');
    if (type == ChatMessageType.text && body == null) {
      throw const FormatException('Text message body is missing.');
    }
    if (type == ChatMessageType.image && rawPath == null) {
      throw const FormatException('Sent image attachment is missing.');
    }
    final rawQuotation = row['quotation'];
    final rawAdditionalCost = row['additional_cost'];
    if (rawQuotation != null && rawQuotation is! Map) {
      throw const FormatException('Chat quotation fields are invalid.');
    }
    if (rawAdditionalCost != null && rawAdditionalCost is! Map) {
      throw const FormatException('Chat additional cost fields are invalid.');
    }
    return ChatMessage(
      id: _requiredString(row, 'message_id'),
      isMine: _requiredBool(row, 'is_mine'),
      type: type,
      deliveryStatus: ChatDeliveryStatus.sent,
      sentAt: _optionalDate(row, 'sent_at'),
      conversationId: _optionalString(row, 'conversation_id'),
      body: body,
      attachment: rawPath == null
          ? null
          : ChatAttachment(objectPath: rawPath, contentType: rawContentType!),
      quotation: type == ChatMessageType.quotation && rawQuotation != null
          ? BookingQuotation.fromMap(_asMap(rawQuotation, 'quotation'))
          : null,
      additionalCost:
          type == ChatMessageType.additionalCost && rawAdditionalCost != null
          ? BookingAdditionalCost.fromMap(
              _asMap(rawAdditionalCost, 'additional cost'),
            )
          : null,
    );
  }
}

class ChatConversation {
  const ChatConversation({
    required this.bookingId,
    required this.conversationId,
    required this.bookingShortCode,
    required this.bookingStatus,
    required this.serviceCategory,
    required this.counterpartDisplayName,
    required this.counterpartAvatarPath,
    required this.counterpartInitial,
    required this.canSend,
    required this.lastMessageId,
    required this.lastMessageType,
    required this.lastMessagePreview,
    required this.lastMessageAt,
    required this.unreadCount,
    required this.otherReadState,
  });

  final String bookingId;
  final String conversationId;
  final String bookingShortCode;
  final String bookingStatus;
  final String serviceCategory;
  final String? counterpartDisplayName;
  final String? counterpartAvatarPath;
  final String? counterpartInitial;
  final bool canSend;
  final String? lastMessageId;
  final ChatMessageType? lastMessageType;
  final String? lastMessagePreview;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final ChatReadState otherReadState;

  factory ChatConversation.fromRow(Map<String, dynamic> row) {
    final rawType = _optionalString(row, 'last_message_type');
    final unread = row['unread_count'];
    if (unread is! num || unread < 0) {
      throw const FormatException('Chat unread count is invalid.');
    }
    return ChatConversation(
      bookingId: _requiredString(row, 'booking_id'),
      conversationId: _requiredString(row, 'conversation_id'),
      bookingShortCode: _requiredString(row, 'booking_short_code'),
      bookingStatus: _requiredString(row, 'booking_status'),
      serviceCategory: _requiredString(row, 'service_category'),
      counterpartDisplayName: _optionalString(row, 'counterpart_display_name'),
      counterpartAvatarPath: _optionalString(row, 'counterpart_avatar_path'),
      counterpartInitial: _optionalString(row, 'counterpart_initial'),
      canSend: _requiredBool(row, 'can_send'),
      lastMessageId: _optionalString(row, 'last_message_id'),
      lastMessageType: rawType == null
          ? null
          : ChatMessageType.fromDatabase(rawType),
      lastMessagePreview: lastMessageTypePreview(
        rawType,
        _optionalString(row, 'last_message_preview'),
      ),
      lastMessageAt: _optionalDate(row, 'last_message_at'),
      unreadCount: unread.toInt(),
      otherReadState: ChatReadState.fromInboxRow(row),
    );
  }
}

class ChatRoom {
  const ChatRoom({
    required this.bookingId,
    required this.bookingShortCode,
    required this.bookingStatus,
    required this.serviceCategory,
    required this.counterpartDisplayName,
    required this.counterpartAvatarPath,
    required this.counterpartInitial,
    required this.canSend,
    required this.conversationId,
    required this.messages,
    required this.otherReadState,
    required this.pageSize,
    this.quotationStatuses = const [],
    this.additionalCostStatuses = const [],
    this.additionalCostSummary = BookingAdditionalCostSummary.empty,
  });

  final String bookingId;
  final String bookingShortCode;
  final String bookingStatus;
  final String serviceCategory;
  final String? counterpartDisplayName;
  final String? counterpartAvatarPath;
  final String? counterpartInitial;
  final bool canSend;
  final String? conversationId;
  final List<ChatMessage> messages;
  final ChatReadState otherReadState;
  final int pageSize;
  final List<BookingQuotationStatusSnapshot> quotationStatuses;
  final List<BookingAdditionalCostStatusSnapshot> additionalCostStatuses;
  final BookingAdditionalCostSummary additionalCostSummary;

  int? get originalAmount => additionalCostSummary.originalAmount;
  int? get approvedAdditionalAmount =>
      additionalCostSummary.approvedAdditionalAmount;
  int? get totalAgreedAmount => additionalCostSummary.totalAgreedAmount;
  List<BookingAdditionalCost> get approvedAdditionalCosts =>
      additionalCostSummary.approvedAdditionalCosts;
  BookingAdditionalCost? get pendingAdditionalCost =>
      additionalCostSummary.pendingAdditionalCost;

  bool get hasConversation => conversationId != null;
  bool get mayHaveOlderMessages => messages.length >= pageSize;
  ChatPageCursor? get nextCursor {
    if (!mayHaveOlderMessages || messages.isEmpty) return null;
    final oldest = messages.first;
    final sentAt = oldest.sentAt;
    return sentAt == null
        ? null
        : ChatPageCursor(at: sentAt, itemId: oldest.id);
  }

  factory ChatRoom.fromRpc(Object? value, {required int pageSize}) {
    final row = _asMap(value, 'room');
    final rawMessages = row['messages'];
    if (rawMessages is! List) {
      throw const FormatException('Chat room messages are invalid.');
    }
    final rawQuotationStatuses = row['quotation_statuses'] ?? const [];
    if (rawQuotationStatuses is! List) {
      throw const FormatException('Chat quotation statuses are invalid.');
    }
    final rawAdditionalCostStatuses =
        row['additional_cost_statuses'] ?? const [];
    if (rawAdditionalCostStatuses is! List) {
      throw const FormatException('Chat additional cost statuses are invalid.');
    }
    final conversationId = _optionalString(row, 'conversation_id');
    if (conversationId == null && rawMessages.isNotEmpty) {
      throw const FormatException('Messages require a conversation.');
    }
    return ChatRoom(
      bookingId: _requiredString(row, 'booking_id'),
      bookingShortCode: _requiredString(row, 'booking_short_code'),
      bookingStatus: _requiredString(row, 'booking_status'),
      serviceCategory: _requiredString(row, 'service_category'),
      counterpartDisplayName: _optionalString(row, 'counterpart_display_name'),
      counterpartAvatarPath: _optionalString(row, 'counterpart_avatar_path'),
      counterpartInitial: _optionalString(row, 'counterpart_initial'),
      canSend: _requiredBool(row, 'can_send'),
      conversationId: conversationId,
      messages: rawMessages
          .map(ChatMessage.fromRoomRow)
          .toList(growable: false),
      otherReadState: ChatReadState.fromRpc({
        'last_read_at': row['other_read_at'],
        'last_read_message_id': row['other_read_message_id'],
      }),
      pageSize: pageSize,
      quotationStatuses: rawQuotationStatuses
          .map(BookingQuotationStatusSnapshot.fromRow)
          .toList(growable: false),
      additionalCostStatuses: rawAdditionalCostStatuses
          .map(BookingAdditionalCostStatusSnapshot.fromRow)
          .toList(growable: false),
      additionalCostSummary: BookingAdditionalCostSummary.fromRow(row),
    );
  }
}

String? lastMessageTypePreview(String? rawType, String? preview) =>
    rawType == ChatMessageType.additionalCost.databaseValue
    ? 'ใบเสนอราคาเพิ่มเติม'
    : preview;

class ChatImageReservation {
  const ChatImageReservation({
    required this.messageId,
    required this.conversationId,
    required this.objectPath,
    required this.uploadStatus,
    required this.deliveryStatus,
  });

  final String messageId;
  final String conversationId;
  final String objectPath;
  final ChatUploadStatus uploadStatus;
  final ChatDeliveryStatus deliveryStatus;

  factory ChatImageReservation.fromRpc(Object? value) {
    final row = _asMap(value, 'image reservation');
    return ChatImageReservation(
      messageId: _requiredString(row, 'message_id'),
      conversationId: _requiredString(row, 'conversation_id'),
      objectPath: _requiredString(row, 'object_path'),
      uploadStatus: ChatUploadStatus.fromDatabase(row['upload_status']),
      deliveryStatus: ChatDeliveryStatus.fromDatabase(row['delivery_status']),
    );
  }
}

class ChatMessageConfirmation {
  const ChatMessageConfirmation({
    required this.messageId,
    required this.deliveryStatus,
    this.conversationId,
  });

  final String messageId;
  final String? conversationId;
  final ChatDeliveryStatus deliveryStatus;

  factory ChatMessageConfirmation.fromRpc(Object? value) {
    final row = _asMap(value, 'message confirmation');
    return ChatMessageConfirmation(
      messageId: _requiredString(row, 'message_id'),
      conversationId: _optionalString(row, 'conversation_id'),
      deliveryStatus: ChatDeliveryStatus.fromDatabase(row['delivery_status']),
    );
  }
}

class ChatPageCursor {
  const ChatPageCursor({required this.at, required this.itemId});
  final DateTime at;
  final String itemId;

  @override
  bool operator ==(Object other) =>
      other is ChatPageCursor && other.at == at && other.itemId == itemId;

  @override
  int get hashCode => Object.hash(at, itemId);
}

class ChatInboxPageRequest {
  const ChatInboxPageRequest({this.cursor, this.limit = 20});
  final ChatPageCursor? cursor;
  final int limit;

  @override
  bool operator ==(Object other) =>
      other is ChatInboxPageRequest &&
      other.cursor == cursor &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(cursor, limit);
}

class ChatRoomPageRequest {
  const ChatRoomPageRequest({
    required this.bookingId,
    this.cursor,
    this.limit = 30,
  });
  final String bookingId;
  final ChatPageCursor? cursor;
  final int limit;

  @override
  bool operator ==(Object other) =>
      other is ChatRoomPageRequest &&
      other.bookingId == bookingId &&
      other.cursor == cursor &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(bookingId, cursor, limit);
}

Map<String, dynamic> _asMap(Object? value, String label) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  throw FormatException('Chat $label response is invalid.');
}

String _requiredString(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value is String && value.trim().isNotEmpty) return value;
  throw FormatException('Chat field $field is missing or invalid.');
}

String? _optionalString(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('Chat field $field is invalid.');
}

bool _requiredBool(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value is bool) return value;
  throw FormatException('Chat field $field is missing or invalid.');
}

DateTime? _optionalDate(Map<String, dynamic> row, String field) {
  final value = row[field];
  if (value == null) return null;
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw FormatException('Chat field $field is invalid.');
}
