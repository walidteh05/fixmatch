import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/booking_additional_cost.dart';

enum BookingAdditionalCostAction {
  approve('approve'),
  reject('reject');

  const BookingAdditionalCostAction(this.databaseValue);
  final String databaseValue;
}

enum BookingAdditionalCostFailureKind {
  invalidInput,
  conflict,
  permissionOrStale,
  network,
  unknown,
}

class BookingAdditionalCostFailure implements Exception {
  const BookingAdditionalCostFailure(this.kind);
  final BookingAdditionalCostFailureKind kind;
}

abstract interface class BookingAdditionalCostRepository {
  Future<BookingAdditionalCost> send(SendBookingAdditionalCostRequest request);

  Future<BookingAdditionalCost> respond({
    required String bookingId,
    required String additionalCostId,
    required BookingAdditionalCostAction action,
  });

  Future<BookingAdditionalCost> withdraw({
    required String bookingId,
    required String additionalCostId,
  });
}

class SupabaseBookingAdditionalCostRepository
    implements BookingAdditionalCostRepository {
  SupabaseBookingAdditionalCostRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<BookingAdditionalCost> send(
    SendBookingAdditionalCostRequest request,
  ) async {
    try {
      final response = await _client.rpc(
        'send_booking_additional_cost',
        params: {
          'p_booking_id': request.bookingId,
          'p_client_message_id': request.clientMessageId,
          'p_description': request.draft.description,
          'p_amount': request.draft.amount,
        },
      );
      return BookingAdditionalCost.fromRpc(response);
    } catch (error) {
      throw _mapFailure(error);
    }
  }

  @override
  Future<BookingAdditionalCost> respond({
    required String bookingId,
    required String additionalCostId,
    required BookingAdditionalCostAction action,
  }) async {
    try {
      final response = await _client.rpc(
        'respond_booking_additional_cost',
        params: {
          'p_booking_id': bookingId,
          'p_additional_cost_id': additionalCostId,
          'p_action': action.databaseValue,
        },
      );
      return BookingAdditionalCost.fromRpc(response);
    } catch (error) {
      throw _mapFailure(error);
    }
  }

  @override
  Future<BookingAdditionalCost> withdraw({
    required String bookingId,
    required String additionalCostId,
  }) async {
    try {
      final response = await _client.rpc(
        'withdraw_booking_additional_cost',
        params: {
          'p_booking_id': bookingId,
          'p_additional_cost_id': additionalCostId,
        },
      );
      return BookingAdditionalCost.fromRpc(response);
    } catch (error) {
      throw _mapFailure(error);
    }
  }

  BookingAdditionalCostFailure _mapFailure(Object error) {
    if (error is BookingAdditionalCostFailure) return error;
    if (error is PostgrestException) {
      return BookingAdditionalCostFailure(switch (error.code) {
        '22023' => BookingAdditionalCostFailureKind.invalidInput,
        // SQLSTATE 23505 covers a reused client ID and the one-pending rule.
        '23505' => BookingAdditionalCostFailureKind.conflict,
        '42501' => BookingAdditionalCostFailureKind.permissionOrStale,
        'PGRST000' ||
        'PGRST001' ||
        'PGRST002' => BookingAdditionalCostFailureKind.network,
        _ => BookingAdditionalCostFailureKind.unknown,
      });
    }
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException) {
      return const BookingAdditionalCostFailure(
        BookingAdditionalCostFailureKind.network,
      );
    }
    return const BookingAdditionalCostFailure(
      BookingAdditionalCostFailureKind.unknown,
    );
  }
}
