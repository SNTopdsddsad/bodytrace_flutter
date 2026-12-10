import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Abstraction over encrypted token/key persistence so tests run in memory.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class StorageKeys {
  const StorageKeys._();

  static const String authToken = 'bodytrace.auth.token';
  static const String apiBaseUrl = 'bodytrace.api.base_url';
  static const String lastCaptureMode = 'bodytrace.ui.last_capture_mode';
  static const String captureDefaultMode = 'bodytrace.ui.capture_default_mode';
  static const String themeMode = 'bodytrace.ui.theme_mode';
  static const String onboardingSeen = 'bodytrace.ui.onboarding_seen.v1';
  static const String deepSeekConfig = 'bodytrace.deepseek.config.v2';
  static const String deepSeekApiKey = 'bodytrace.deepseek.api_key';
  static const String deepSeekBaseUrl = 'bodytrace.deepseek.base_url';
  static const String deepSeekModel = 'bodytrace.deepseek.model';
  static const String pushDeviceId = 'bodytrace.device.push_id';
}

class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  FlutterSecureKeyValueStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    await _storage.write(key: key, value: value);
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {
      // 避免个别系统 Keychain 瞬态异常阻断冷启动或登出清场链路。
    }
  }
}

class MemoryKeyValueStore implements SecureKeyValueStore {
  final Map<String, String> _values = <String, String>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

/// Non-sensitive preference persistence (server base URL, UI flags).
class AppPreferences {
  AppPreferences(this._prefs);

  final SharedPreferences? _prefs;
  final Map<String, String> _fallback = <String, String>{};

  static Future<AppPreferences> create() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return AppPreferences(prefs);
    } catch (_) {
      return AppPreferences(null);
    }
  }

  String? getString(String key) => _prefs?.getString(key) ?? _fallback[key];

  Future<void> setString(String key, String value) async {
    _fallback[key] = value;
    await _prefs?.setString(key, value);
  }

  Future<void> remove(String key) async {
    _fallback.remove(key);
    await _prefs?.remove(key);
  }
}
