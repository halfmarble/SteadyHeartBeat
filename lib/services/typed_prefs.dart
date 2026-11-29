import 'package:shared_preferences/shared_preferences.dart';

extension TypedPrefs on SharedPreferences {
  /// The stored value of [key] when it is a [T], else null. The plain getters
  /// (getInt, getBool, ...) throw on a stored value of another type (a key an
  /// older build stored as another type, a damaged plist), which stops the
  /// launch load part way; read this way such a value counts as unset and its
  /// default applies.
  T? typed<T>(String key) {
    final v = get(key);
    return v is T ? v : null;
  }
}
