import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'backup_exclusion.dart';

/// On-device store for the user's personal health data — age, biological sex,
/// self-reported conditions, manual biometric overrides (HRV / VO₂max / resting
/// HR / weight), and the derived HR zones.
///
/// This data is deliberately kept OUT of `shared_preferences`: on iOS that maps
/// to NSUserDefaults, which is included in iCloud/iTunes device backups. Here it
/// lives in a single JSON file under a directory we mark excluded-from-backup
/// (the same native `excludeFromBackup` channel the session store uses), so the
/// health data never leaves the device. App settings (voice, intervals, units…)
/// stay in shared_preferences — they're not health data.
class HealthProfileStore {
  static const _filename = 'health_profile.json';

  /// The file lives in a dedicated `private/` subdirectory (NOT `sessions/`,
  /// whose `*.json` files are enumerated as workout sessions).
  static Future<File> _file() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/private');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    // Personal health data — keep it off device backups.
    await BackupExclusion.ensureExcluded(dir);
    return File('${dir.path}/$_filename');
  }

  /// Set when the launch load found a stored profile it could not read (it
  /// may be fine and only unreadable now): every [save] is then refused until
  /// the next launch, so neither the launch write-back nor a later setter
  /// replaces it with the in-memory defaults. Only a load asked to hold
  /// (`holdSavesOnReadError`, the provider's launch load) sets it; [clear]
  /// lifts it once the file is gone. Nothing tells the user: if the file
  /// stays unreadable, no profile change is kept until Delete all data.
  static bool _savesHeld = false;

  /// Every [save] and [clear] runs after the one before has finished, so two
  /// saves never share the temp file and a save queued before a clear cannot
  /// land after it.
  static Future<void> _queue = Future<void>.value();

  static Future<T> _serial<T>(Future<T> Function() op) {
    final next = _queue.then((_) => op());
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  @visibleForTesting
  static void debugResetForTest() {
    _savesHeld = false;
    _queue = Future<void>.value();
  }

  /// Returns the stored health map, or an empty map if none exists yet. A
  /// file that cannot be read returns an empty map, and with
  /// [holdSavesOnReadError] also holds every save (see [_savesHeld]); one that
  /// is read but cannot be parsed returns an empty map and is replaced by the
  /// next save (its bytes hold nothing the app can use). Only a missing file
  /// counts as "none yet": the file is read directly, with no exists check,
  /// whose failure would also read as missing. Logs name the error's type
  /// only: a parse error quotes the file's text.
  static Future<Map<String, dynamic>> load(
      {bool holdSavesOnReadError = false}) async {
    final List<int> bytes;
    try {
      final f = await _file();
      bytes = await f.readAsBytes();
    } on PathNotFoundException {
      return {};
    } catch (e) {
      if (holdSavesOnReadError) _savesHeld = true;
      debugPrint('HealthProfileStore.load: read failed (${e.runtimeType})'
          '${holdSavesOnReadError ? '; saves held until the next launch' : ''}');
      return {};
    }
    if (bytes.isEmpty) return {};
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map<String, dynamic>) return decoded;
      debugPrint('HealthProfileStore.load: not a JSON object; starting empty');
    } catch (e) {
      debugPrint('HealthProfileStore.load: unparsable (${e.runtimeType}); '
          'starting empty');
    }
    return {};
  }

  /// Deletes the stored health profile file and any temp file a cut-short
  /// [save] left. Used by the "Delete all data" action. Best-effort: a
  /// failure is logged and swallowed (a missing file is already the desired
  /// end state).
  static Future<void> clear() => _serial(() async {
        try {
          final f = await _file();
          if (f.existsSync()) await f.delete();
          final tmp = File('${f.path}.tmp');
          if (tmp.existsSync()) await tmp.delete();
          _savesHeld = false; // nothing stored is left to protect
        } catch (e) {
          debugPrint('HealthProfileStore.clear: ${e.runtimeType}');
        }
      });

  /// Overwrites the stored health map. Returns true on success. A write failure
  /// is logged and returns false so the caller can decide whether it's safe to
  /// drop the legacy backed-up copy — the in-memory values remain authoritative
  /// for the session, and the next save retries. Refused while [_savesHeld].
  /// The map goes to a temp file first, then is renamed over the profile, so a
  /// write cut short leaves the previous profile whole.
  static Future<bool> save(Map<String, dynamic> data) => _serial(() async {
        if (_savesHeld) return false;
        try {
          final f = await _file();
          final tmp = File('${f.path}.tmp');
          await tmp.writeAsString(jsonEncode(data), flush: true);
          await tmp.rename(f.path);
          return true;
        } catch (e) {
          debugPrint('HealthProfileStore.save: ${e.runtimeType}');
          return false;
        }
      });
}
