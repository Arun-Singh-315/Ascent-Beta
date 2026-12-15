import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import 'fin_engine.dart';
import 'fin_sms_sync.dart' show FinSyncReport;
import 'fin_types.dart';

/// One email, as little as the engine needs: who sent it, the subject and
/// Gmail's short preview (no full body is downloaded).
class GmailMessage {
  const GmailMessage(this.id, this.from, this.subject, this.snippet, this.at);
  final String id, from, subject, snippet;
  final DateTime at;
}

/// Thrown when Gmail needs the user to sign in again.
class GmailSignInNeeded implements Exception {}

/// Gmail, read-only.
abstract class GmailGateway {
  /// Whether this build can talk to Gmail at all (a Google Cloud client
  /// is configured).
  bool get available;

  /// Signs in and asks for read-only Gmail access; the account's address,
  /// or null when the user says no.
  Future<String?> connect();
  Future<void> disconnect();

  /// Message ids matching [query], newest first, one page at a time.
  Future<({List<String> ids, String? next})> list(String query, {String? page});
  Future<GmailMessage> get(String id);
}

/// Google Sign-In for access, then the Gmail REST API with that token.
/// The client id comes from the build:
/// `--dart-define=GOOGLE_WEB_CLIENT_ID=…apps.googleusercontent.com`.
class DeviceGmailGateway implements GmailGateway {
  static const _clientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  static const _scope = 'https://www.googleapis.com/auth/gmail.readonly';

  bool _ready = false;
  GoogleSignInAccount? _account;

  @override
  bool get available => _clientId.isNotEmpty;

  Future<void> _init() async {
    if (_ready) return;
    await GoogleSignIn.instance.initialize(serverClientId: _clientId);
    _ready = true;
  }

  @override
  Future<String?> connect() async {
    await _init();
    try {
      final a = await GoogleSignIn.instance.authenticate(
        scopeHint: const [_scope],
      );
      await a.authorizationClient.authorizeScopes(const [_scope]);
      _account = a;
      return a.email;
    } on GoogleSignInException {
      return null;
    }
  }

  @override
  Future<void> disconnect() async {
    await _init();
    _account = null;
    await GoogleSignIn.instance.disconnect();
  }

  Future<String> _token() async {
    await _init();
    _account ??= await GoogleSignIn.instance.attemptLightweightAuthentication();
    final auth = await _account?.authorizationClient.authorizationForScopes(
      const [_scope],
    );
    if (auth == null) throw GmailSignInNeeded();
    return auth.accessToken;
  }

  Future<Map<String, dynamic>> _get(String path) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(
        Uri.parse('https://gmail.googleapis.com/gmail/v1/users/me/$path'),
      );
      req.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${await _token()}',
      );
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 401 || res.statusCode == 403) {
        throw GmailSignInNeeded();
      }
      if (res.statusCode != 200) throw HttpException('Gmail ${res.statusCode}');
      return jsonDecode(body) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  @override
  Future<({List<String> ids, String? next})> list(
    String query, {
    String? page,
  }) async {
    final q = Uri.encodeQueryComponent(query);
    final j = await _get(
      'messages?q=$q&maxResults=100${page == null ? '' : '&pageToken=$page'}',
    );
    return (
      ids: [
        for (final m in (j['messages'] as List?) ?? const [])
          '${(m as Map)['id']}',
      ],
      next: j['nextPageToken'] as String?,
    );
  }

  @override
  Future<GmailMessage> get(String id) async {
    final j = await _get(
      'messages/$id?format=metadata&metadataHeaders=From&metadataHeaders=Subject',
    );
    String header(String name) {
      for (final h
          in ((j['payload'] as Map?)?['headers'] as List?) ?? const []) {
        if ('${(h as Map)['name']}'.toLowerCase() == name.toLowerCase()) {
          return '${h['value']}';
        }
      }
      return '';
    }

    return GmailMessage(
      id,
      header('From'),
      header('Subject'),
      _unescape('${j['snippet'] ?? ''}'),
      DateTime.fromMillisecondsSinceEpoch(
        int.tryParse('${j['internalDate']}') ?? 0,
      ),
    );
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ');
}

/// Reads bank and payment alert emails into the money engine: only the
/// sender, subject and Gmail's preview, only for mail that looks like a
/// transaction, read-only. Gmail is online, so a sync that cannot reach it
/// just waits for the next one.
class FinGmailSync {
  FinGmailSync(
    this.db,
    this.engine,
    this.gateway,
    this.prefs, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final FinEngine engine;
  final GmailGateway gateway;
  final SharedPreferences prefs;
  final DateTime Function() _clock;

  static const enabledKey = 'fin_gmail_enabled_v1';
  static const accountKey = 'fin_gmail_account_v1';
  static bool isOn(SharedPreferences prefs) =>
      prefs.getBool(enabledKey) ?? false;

  /// At most this many emails per sync, so a long history never makes the
  /// app work for long at once; the next sync carries on.
  static const perSync = 300;

  /// How many ids one sync lists at most (ids are tiny; this only bounds
  /// a huge first import).
  static const maxListed = 5000;

  /// What Gmail is asked for: transaction words, nothing from spam or bin.
  static const _words =
      '(debited OR credited OR "transaction alert" OR "UPI" OR refund OR refunded OR "payment of" OR "payment received" OR "spent" OR "withdrawn" '
      // Life Radar: what is coming up, and payments that failed.
      'OR mandate OR "e-mandate" OR autopay OR "auto pay" OR "due date" OR "amount due" OR renew OR renews OR "premium due" OR "could not be completed" OR declined)';

  String? get account => prefs.getString(accountKey);

  Future<FinSyncReport>? _running;

  Future<FinSourceState?> state() => (db.select(
    db.finSourceTable,
  )..where((s) => s.source.equals(FinSource.email.name))).getSingleOrNull();

  Future<void> _save(FinSourceTableCompanion c) => db
      .into(db.finSourceTable)
      .insertOnConflictUpdate(
        c.copyWith(
          source: Value(FinSource.email.name),
          updatedAt: Value(_clock()),
        ),
      );

  /// Signs in, then reads the last [days] days. Null when the user says
  /// no.
  Future<FinSyncReport?> turnOn({required int days}) async {
    final email = await gateway.connect();
    if (email == null) return null;
    await prefs.setString(accountKey, email);
    await prefs.setBool(enabledKey, true);
    await _save(
      FinSourceTableCompanion(
        enabled: const Value(true),
        historyFrom: Value(_clock().subtract(Duration(days: days))),
        checkpoint: const Value(null),
        lastError: const Value(null),
      ),
    );
    return sync();
  }

  /// Signs in again after Google asked for it, carrying on from where the
  /// last sync stopped. Null when the user says no.
  Future<FinSyncReport?> reconnect() async {
    final email = await gateway.connect();
    if (email == null) return null;
    await prefs.setString(accountKey, email);
    await _save(const FinSourceTableCompanion(lastError: Value(null)));
    return sync();
  }

  /// Disconnects Gmail (Google forgets the access too). With [forget],
  /// what was read is deleted; recorded payments stay.
  Future<void> turnOff({bool forget = false}) async {
    await prefs.setBool(enabledKey, false);
    await prefs.remove(accountKey);
    await _save(const FinSourceTableCompanion(enabled: Value(false)));
    try {
      await gateway.disconnect();
    } catch (_) {}
    if (forget) await engine.forgetSource(FinSource.email);
  }

  Future<FinSyncReport> sync() =>
      _running ??= _sync().whenComplete(() => _running = null);

  Future<FinSyncReport> _sync() async {
    final s = await state();
    if (s == null || !s.enabled) return const FinSyncReport();
    final from = s.historyFrom ?? _clock().subtract(const Duration(days: 30));
    var since = s.checkpoint == null
        ? from
        : s.checkpoint!.subtract(const Duration(hours: 1));
    if (since.isBefore(from)) since = from;
    final query =
        '$_words after:${since.millisecondsSinceEpoch ~/ 1000} -in:spam -in:trash';
    var read = 0, created = 0, linked = 0, review = 0, ignored = 0;
    DateTime? newest = s.checkpoint;
    try {
      // Gmail lists newest first. Gather the ids (cheap), then read the
      // oldest unread first, at most [perSync]: the checkpoint only moves
      // forward, and the next sync carries on with the newer ones.
      final ids = <String>[];
      String? page;
      do {
        final r = await gateway.list(query, page: page);
        ids.addAll(r.ids);
        page = r.next;
      } while (page != null && ids.length < maxListed);
      final batch = ids.reversed.take(perSync);
      for (final id in batch) {
        final m = await gateway.get(id);
        read++;
        final res = await engine.ingest(
          FinRawInput(
            source: FinSource.email,
            sourceRecordId: 'gmail:${m.id}',
            sender: m.from,
            body: '${m.subject}. ${m.snippet}',
            receivedAt: m.at,
          ),
        );
        switch (res.outcome) {
          case FinOutcome.created:
            created++;
          case FinOutcome.linked:
            linked++;
          case FinOutcome.review:
            review++;
          case FinOutcome.ignored || FinOutcome.duplicateMessage:
            ignored++;
          case FinOutcome.alreadySeen || FinOutcome.failed:
            break;
        }
        if (newest == null || m.at.isAfter(newest)) newest = m.at;
      }
    } on GmailSignInNeeded {
      await _save(
        FinSourceTableCompanion(
          lastError: const Value('Sign in to Gmail again'),
          checkpoint: Value(newest),
        ),
      );
      return FinSyncReport(
        read: read,
        created: created,
        linked: linked,
        review: review,
        ignored: ignored,
        error: 'Sign in to Gmail again',
      );
    } catch (_) {
      // Offline or Gmail unreachable: keep what was read, try next time.
      await _save(
        FinSourceTableCompanion(
          lastError: const Value('Offline · will try again'),
          checkpoint: Value(newest),
        ),
      );
      return FinSyncReport(
        read: read,
        created: created,
        linked: linked,
        review: review,
        ignored: ignored,
        error: 'Offline · will try again',
      );
    }
    await _save(
      FinSourceTableCompanion(
        checkpoint: Value(newest),
        lastSyncAt: Value(_clock()),
        lastError: const Value(null),
        lastFound: Value(created + linked),
      ),
    );
    return FinSyncReport(
      read: read,
      created: created,
      linked: linked,
      review: review,
      ignored: ignored,
    );
  }
}
