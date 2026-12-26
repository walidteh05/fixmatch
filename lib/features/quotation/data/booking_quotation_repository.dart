import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/booking_quotation.dart';

enum QuotationResponseAction {
  accept('accept'),
  requestRevision('request_revision');

  const QuotationResponseAction(this.databaseValue);
  final String databaseValue;
}

/// An immutable send command. Retrying this command reuses the same ID and data.
class SendBookingQuotationRequest {
  const SendBookingQuotationRequest({
    required this.bookingId,
    required this.clientMessageId,
    required this.draft,
  });

  final String bookingId;
  final String clientMessageId;
  final BookingQuotationDraft draft;
}

enum BookingQuotationFailureKind {
  invalidInput,
  duplicateClientMessageId,
  permissionOrStale,
  network,
  unknown,
}

class BookingQuotationFailure implements Exception {
  const BookingQuotationFailure(this.kind);
  final BookingQuotationFailureKind kind;
}

abstract interface class BookingQuotationRepository {
  Future<BookingQuotation> send(SendBookingQuotationRequest request);

  Future<BookingQuotation> respond({
    required String bookingId,
    required String quotationId,
    required QuotationResponseAction action,
  });
}

class SupabaseBookingQuotationRepository implements BookingQuotationRepository {
  SupabaseBookingQuotationRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<BookingQuotation> send(SendBookingQuotationRequest request) async {
    try {
      final response = await _client.rpc(
        'send_booking_quotation',
        params: {
          'p_booking_id': request.bookingId,
          'p_client_message_id': request.clientMessageId,
          'p_description': request.draft.description,
          'p_total_amount': request.draft.totalAmount,
        },
      );
      return BookingQuotation.fromRpc(response);
    } catch (error) {
      throw _mapFailure(error);
    }
  }

  @override
  Future<BookingQuotation> respond({
    required String bookingId,
    required String quotationId,
    required QuotationResponseAction action,
  }) async {
    try {
      final response = await _client.rpc(
        'respond_booking_quotation',
        params: {
          'p_booking_id': bookingId,
          'p_quotation_id': quotationId,
          'p_action': action.databaseValue,
        },
      );
      return BookingQuotation.fromRpc(response);
    } catch (error) {
      throw _mapFailure(error);
    }
  }

  BookingQuotationFailure _mapFailure(Object error) {
    if (error is BookingQuotationFailure) return error;
    if (error is PostgrestException) {
      return BookingQuotationFailure(switch (error.code) {
        '22023' => BookingQuotationFailureKind.invalidInput,
        '23505' => BookingQuotationFailureKind.duplicateClientMessageId,
        // The RPC intentionally shares this response for stale and unauthorized.
        '42501' => BookingQuotationFailureKind.permissionOrStale,
        'PGRST000' => BookingQuotationFailureKind.network,
        _ => BookingQuotationFailureKind.unknown,
      });
    }
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException) {
      return const BookingQuotationFailure(BookingQuotationFailureKind.network);
    }
    return const BookingQuotationFailure(BookingQuotationFailureKind.unknown);
  }
}
