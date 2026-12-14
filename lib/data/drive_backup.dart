import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'backup.dart';
import 'db/database.dart';

/// Only the app's hidden folder in the user's own Drive; Nurday cannot see
/// any other file there.
const driveScope = 'https://www.googleapis.com/auth/drive.appdata';
const driveFileName = 'nurday-backup.json';

class DriveException implements Exception {
  const DriveException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Google authorization for the Drive app folder; faked in tests.
abstract interface class GoogleAuth {
  /// An access token, or null if the user has to be asked and [prompt] is
  /// false (background backups never show a dialog).
  Future<String?> token({required bool prompt});
  Future<void> signOut();
}

class GoogleSignInAuth implements GoogleAuth {
  bool _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    await GoogleSignIn.instance.initialize();
    _ready = true;
  }

  @override
  Future<String?> token({required bool prompt}) async {
    try {
      await _init();
      final client = GoogleSignIn.instance.authorizationClient;
      final authz =
          await client.authorizationForScopes(const [driveScope]) ??
          (prompt ? await client.authorizeScopes(const [driveScope]) : null);
      return authz?.accessToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      if (isSetupError(e)) {
        throw const DriveException(
          "Google sign-in isn't set up for this version of Nurday yet, so "
          "Drive backup can't connect. Your data is safe on this phone.",
        );
      }
      throw const DriveException(
        'Google sign-in is not available. Try again later.',
      );
    }
  }

  /// Google refuses sign-in when the app's package name and signing key are
  /// not registered for its OAuth client (DEVELOPER_ERROR, code 10): a
  /// preview build, or a Play build whose app-signing key is missing. That is
  /// not something trying again fixes, so it gets its own message.
  static bool isSetupError(GoogleSignInException e) =>
      e.code == GoogleSignInExceptionCode.providerConfigurationError ||
      e.code == GoogleSignInExceptionCode.clientConfigurationError ||
      RegExp(r'(^|\D)10:|DEVELOPER_ERROR').hasMatch(e.description ?? '');

  @override
  Future<void> signOut() async {
    try {
      await _init();
      await GoogleSignIn.instance.disconnect();
    } catch (_) {}
  }
}

/// One backup file in the Drive app folder, via the Drive v3 REST API.
class DriveBackup {
  DriveBackup(this._http);
  final http.Client _http;

  static const _api = 'https://www.googleapis.com/drive/v3/files';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3/files';

  Map<String, String> _auth(String token) => {'Authorization': 'Bearer $token'};

  Future<({String id, DateTime modified})?> _find(String token) async {
    final uri = Uri.parse(_api).replace(
      queryParameters: {
        'spaces': 'appDataFolder',
        'q': "name = '$driveFileName' and trashed = false",
        'fields': 'files(id, modifiedTime)',
        'orderBy': 'modifiedTime desc',
        'pageSize': '1',
      },
    );
    final res = await _send(() => _http.get(uri, headers: _auth(token)));
    final files = (jsonDecode(res.body) as Map)['files'] as List? ?? const [];
    if (files.isEmpty) return null;
    final f = files.first as Map;
    return (
      id: f['id'] as String,
      modified: DateTime.parse(f['modifiedTime'] as String).toLocal(),
    );
  }

  /// When the Drive copy was last written, or null if there is none.
  Future<DateTime?> lastBackup(String token) async =>
      (await _find(token))?.modified;

  /// Writes [json] as the single backup file, replacing the previous one.
  Future<void> upload(String token, String json) async {
    final existing = await _find(token);
    if (existing != null) {
      await _send(
        () => _http.patch(
          Uri.parse('$_upload/${existing.id}?uploadType=media'),
          headers: {..._auth(token), 'Content-Type': 'application/json'},
          body: utf8.encode(json),
        ),
      );
      return;
    }
    const boundary = 'nurday-backup-boundary';
    final body = [
      '--$boundary',
      'Content-Type: application/json; charset=UTF-8',
      '',
      jsonEncode({
        'name': driveFileName,
        'parents': ['appDataFolder'],
      }),
      '--$boundary',
      'Content-Type: application/json',
      '',
      json,
      '--$boundary--',
      '',
    ].join('\r\n');
    await _send(
      () => _http.post(
        Uri.parse('$_upload?uploadType=multipart'),
        headers: {
          ..._auth(token),
          'Content-Type': 'multipart/related; boundary=$boundary',
        },
        body: utf8.encode(body),
      ),
    );
  }

  /// The Drive copy, or null if there is none.
  Future<String?> download(String token) async {
    final f = await _find(token);
    if (f == null) return null;
    final res = await _send(
      () => _http.get(
        Uri.parse('$_api/${f.id}?alt=media'),
        headers: _auth(token),
      ),
    );
    return utf8.decode(res.bodyBytes);
  }

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    final http.Response res;
    try {
      res = await call();
    } catch (_) {
      throw const DriveException(
        'Could not reach Google Drive. Check your connection.',
      );
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw const DriveException(
        'Google Drive access was refused. Connect again in Settings.',
      );
    }
    if (res.statusCode >= 300) {
      throw DriveException('Google Drive error ${res.statusCode}.');
    }
    return res;
  }
}

/// What happened when the user connected Google Drive.
enum DriveConnectStatus {
  /// The Google dialog was cancelled; nothing changed.
  cancelled,

  /// Connected, and this phone's data was backed up.
  connected,

  /// Drive already holds a backup (say, from before a reinstall). Nothing
  /// was uploaded and automatic backups stay off until the user restores it
  /// or chooses to replace it.
  backupFound,
}

typedef DriveConnectResult = ({DriveConnectStatus status, DateTime? existing});

/// Backs the database up to Drive and restores it from there.
class DriveSync {
  DriveSync({
    required this.db,
    required this.auth,
    required this.drive,
    required this.now,
  });
  final AppDatabase db;
  final GoogleAuth auth;
  final DriveBackup drive;
  final DateTime Function() now;

  static const every = Duration(hours: 20);

  /// Asks for access (with a Google dialog if needed). With no backup in
  /// Drive yet, turns backups on and makes the first one. If Drive already
  /// has one, uploads nothing, so it is never overwritten before the user
  /// could restore it; see [replaceAndConnect] and [restore].
  Future<DriveConnectResult> connect() async {
    final token = await auth.token(prompt: true);
    if (token == null) {
      return (status: DriveConnectStatus.cancelled, existing: null);
    }
    final existing = await drive.lastBackup(token);
    if (existing != null) {
      return (status: DriveConnectStatus.backupFound, existing: existing);
    }
    await _upload(token);
    await db.putSetting('driveBackup', 'true');
    return (status: DriveConnectStatus.connected, existing: null);
  }

  /// Overwrites the Drive backup with this phone's data and turns daily
  /// backups on. Returns false if the user cancelled the Google dialog.
  Future<bool> replaceAndConnect() async {
    final token = await auth.token(prompt: true);
    if (token == null) return false;
    await _upload(token);
    await db.putSetting('driveBackup', 'true');
    return true;
  }

  Future<void> disconnect() async {
    await db.putSetting('driveBackup', 'false');
    await auth.signOut();
  }

  /// Backs up now. [prompt] false never shows a dialog and skips quietly if
  /// access would need one.
  Future<bool> backUp({bool prompt = true}) {
    // The app start and a resume can both ask for the daily backup at once;
    // two uploads racing would each find no file and create two.
    return _running ??= _backUp(prompt).whenComplete(() => _running = null);
  }

  Future<bool>? _running;

  Future<bool> _backUp(bool prompt) async {
    final token = await auth.token(prompt: prompt);
    if (token == null) return false;
    await _upload(token);
    return true;
  }

  /// How long the daily backup may be late before Settings says so: the
  /// automatic one never shows a Google dialog, so when Google wants the
  /// account confirmed it can only wait for "Back up now".
  static const overdue = Duration(days: 2);

  /// The daily automatic backup: only when turned on and the last one is
  /// older than [every]. Never throws.
  Future<void> backUpIfDue(Map<String, String> settings) async {
    if (settings['driveBackup'] != 'true') return;
    final last = DateTime.tryParse(settings['driveLastBackup'] ?? '');
    if (last != null && now().difference(last) < every) return;
    try {
      await backUp(prompt: false);
    } catch (_) {}
  }

  /// Merges or replaces with the Drive copy. Null if there is no copy or the
  /// user cancelled. With [connect], daily backups are turned on afterwards
  /// (the user chose to restore the backup found when connecting).
  Future<ImportSummary?> restore(
    ImportMode mode, {
    bool connect = false,
  }) async {
    final token = await auth.token(prompt: true);
    if (token == null) return null;
    final json = await drive.download(token);
    if (json == null) return null;
    final keep = (await db.watchSettings().first).entries.where(
      (e) => e.key.startsWith('drive'),
    );
    final summary = await db.importJson(json, mode);
    // Keep this phone's Drive connection, whatever the backup says.
    for (final e in keep.toList()) {
      await db.putSetting(e.key, e.value);
    }
    if (connect) await db.putSetting('driveBackup', 'true');
    return summary;
  }

  Future<void> _upload(String token) async {
    final t = now();
    await drive.upload(token, await db.exportJson(t));
    await db.putSetting('driveLastBackup', t.toIso8601String());
  }
}
