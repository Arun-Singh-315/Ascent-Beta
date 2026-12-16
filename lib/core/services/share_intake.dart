import 'dart:async';
import 'dart:io' show Platform;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import '../travel/booking_providers.dart';
import '../travel/ticket_parser.dart';

/// Things shared to Ascent from another app ("Share → Ascent"): photos, PDFs
/// and booking messages go to Travel to be read as tickets; any other text
/// becomes a thought in Mindspace. The app opens whichever it was.
///
/// Android only for now (an intent filter in AndroidManifest.xml); iOS needs
/// a Share Extension target, which is not set up yet.
class ShareIntake {
  ShareIntake._();

  static StreamSubscription<List<SharedMediaFile>>? _sub;

  /// [container] returns the live provider container (it is replaced when
  /// the workspace restarts). [open] shows the saved thought.
  static Future<void> start({
    required ProviderContainer Function() container,
    required void Function(String location) open,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final intake = ReceiveSharingIntent.instance;
      _sub ??= intake.getMediaStream().listen(
        (items) => _save(items, container(), open),
        onError: (_) {},
      );
      final initial = await intake.getInitialMedia();
      if (initial.isNotEmpty) {
        await _save(initial, container(), open);
        await intake.reset();
      }
    } catch (e) {
      debugPrint('Share intake unavailable: $e');
    }
    // One that came while the app was starting is handed over now.
    try {
      await const MethodChannel('ascent/open').invokeMethod('sharesReady');
    } catch (_) {}
  }

  /// What a share holds for Travel: its photos and PDFs, and its text when
  /// that reads like a booking. Null when there is nothing for Travel.
  @visibleForTesting
  static ({List<String> files, String? text})? tickets(
    List<SharedMediaFile> items,
  ) {
    final files = [
      for (final i in items)
        if (i.type == SharedMediaType.image ||
            (i.type == SharedMediaType.file &&
                (i.mimeType == 'application/pdf' ||
                    i.path.toLowerCase().endsWith('.pdf'))))
          i.path,
    ];
    final text = _textOf(items);
    final ticket = const TicketParser().looksLikeTicket(text);
    if (files.isEmpty && !ticket) return null;
    return (files: files, text: ticket ? text : null);
  }

  static String _textOf(List<SharedMediaFile> items) => items
      .where(
        (i) => i.type == SharedMediaType.text || i.type == SharedMediaType.url,
      )
      .map((i) => i.path.trim())
      .where((t) => t.isNotEmpty)
      .join('\n');

  /// Saves shared text and links as one thought. Files are not thoughts.
  @visibleForTesting
  static Future<int?> save(
    List<SharedMediaFile> items,
    ThoughtDao dao,
  ) async {
    final text = _textOf(items);
    if (text.isEmpty) return null;
    return dao.insertThought(
      ThoughtTableCompanion.insert(
        content: text.length > 5000 ? text.substring(0, 5000) : text,
        mood: const Value('thought'),
      ),
    );
  }

  static Future<void> _save(
    List<SharedMediaFile> items,
    ProviderContainer container,
    void Function(String location) open,
  ) async {
    try {
      final ticket = tickets(items);
      if (ticket != null) {
        // A note that came along with a photo is still kept in Mindspace.
        if (ticket.text == null) {
          await save(items, container.read(thoughtDaoProvider));
        }
        container
            .read(sharedTicketsProvider.notifier)
            .put(files: ticket.files, text: ticket.text);
        open(
          '/travel/add-booking?share=${DateTime.now().millisecondsSinceEpoch}',
        );
        return;
      }
      final id = await save(items, container.read(thoughtDaoProvider));
      if (id != null) open('/thought-wall?thought=$id');
    } catch (e) {
      debugPrint('Could not save shared text: $e');
    }
  }
}
