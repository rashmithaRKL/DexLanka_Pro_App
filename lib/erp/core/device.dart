import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'api.dart';

const deviceStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(
    resetOnError: false,
    storageNamespace: 'dexlanka_work',
  ),
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.unlocked_this_device,
  ),
);

/// The language choice stays on this device. Without storage it lasts one session.
Future<String?> savedLanguage() async {
  try {
    return await deviceStorage.read(key: 'language');
  } catch (_) {
    return null;
  }
}

Future<void> saveLanguage(String value) async {
  try {
    await deviceStorage.write(key: 'language', value: value);
  } catch (_) {
    // The choice still applies until the app closes.
  }
}

class DeviceUnlock {
  DeviceUnlock(this.api);
  final ErpApi api;
  static const _protected = FlutterSecureStorage(
    aOptions: AndroidOptions.biometric(
      storageNamespace: 'dexlanka_session',
      resetOnError: false,
      enforceBiometrics: true,
      requireBiometricsPerOperation: true,
      biometricType: AndroidBiometricType.strongBiometricOnly,
      biometricPromptTitle: 'Unlock DexLanka Pro',
    ),
    iOptions: IOSOptions(
      accountName: 'dexlanka_session',
      accessibility: KeychainAccessibility.passcode,
      accessControlFlags: [AccessControlFlag.biometryCurrentSet],
    ),
  );

  String get marker => 'unlock.${Uri.encodeComponent(api.server.origin)}';
  Future<bool> enabled() async {
    try {
      return await deviceStorage.read(key: marker) != null;
    } catch (_) {
      return false;
    }
  }

  Future<void> forget() async {
    final key = await deviceStorage.read(key: marker);
    if (key == null) return;
    await deviceStorage.delete(key: marker);
    await _protected.delete(key: key);
  }

  Future<void> save() async {
    final cookie = api.sessionCookie;
    final auth = LocalAuthentication();
    if ((await auth.getAvailableBiometrics()).isEmpty) {
      throw const ErpError(
        'Enroll Face ID or a fingerprint in your device settings first.',
      );
    }
    final key = commandKey();
    await _protected.write(key: key, value: cookie);
    await deviceStorage.write(key: marker, value: key);
  }

  Future<Json> unlock() async {
    final key = await deviceStorage.read(key: marker);
    if (key == null) throw const ErpError('Sign in with your password.');
    final value = await _protected.read(key: key);
    if (value == null) {
      throw const ErpError('Sign in again to renew biometric unlock.');
    }
    return api.restore(value);
  }
}

/// Each entry is stored separately. Only the exact origin, tenant, company and
/// user that created an entry can list, post or remove it.
class WorkStore {
  WorkStore(this.api, this.user, {this.storage = deviceStorage});
  final ErpApi api;
  final Json user;
  final FlutterSecureStorage storage;
  String get scope => base64Url.encode(
    utf8.encode(
      jsonEncode([
        api.server.origin,
        user.object('tenant')['id'],
        user.object('company')['id'],
        user['id'],
      ]),
    ),
  );
  String get prefix => 'dexlanka.v1.$scope.';
  Future<List<Json>> list() async {
    try {
      final all = await storage.readAll();
      final jobs = <Json>[];
      for (final entry in all.entries.where(
        (row) => row.key.startsWith(prefix),
      )) {
        final job = jsonDecode(entry.value) as Json;
        if (job['scope'] == scope && entry.key == '$prefix${job["key"]}') {
          jobs.add(job);
        }
      }
      jobs.sort((a, b) => a.label('saved').compareTo(b.label('saved')));
      return jobs;
    } catch (_) {
      throw const ErpError('Cannot read saved work on this device.');
    }
  }

  // Store just the form fields. Never keep prices, account profiles or audit trails.
  Future<void> prepare(bool count, Json detail) async {
    final kind = count ? 'count' : 'order';
    final row = detail.object(kind);
    Json only(Json source, List<String> keys) => {
      for (final key in keys)
        if (source.containsKey(key)) key: source[key],
    };
    final form = <String, dynamic>{
      kind: only(row, ['id', 'number', 'supplier', 'warehouse', 'status']),
      'lines': [
        for (final line in detail.rows('lines'))
          only(line, [
            'id',
            'item_id',
            'sku',
            'item',
            'uom',
            'lot',
            'entry_version',
            'outstanding',
            'counted_qty',
          ]),
      ],
      if (!count)
        'warehouses': [
          for (final warehouse in detail.rows('warehouses'))
            only(warehouse, ['id', 'name']),
        ],
    };
    final key = 'form.$kind.${Uri.encodeComponent(row["id"])}';
    await save('form', row['id'], row.label('number'), key, form, []);
  }

  Future<Json> save(
    String type,
    String id,
    String title,
    String key,
    Json body,
    List<String> lines,
  ) async {
    if (type == 'receipt') {
      final pending = await list();
      if (pending.any(
        (job) =>
            job['type'] == 'receipt' &&
            job['id'] == id &&
            job['key'] != key &&
            job.object('body')['deliveryNote'] == body['deliveryNote'],
      )) {
        throw const ErpError(
          'This delivery note is already saved. Review it under Stock operations before submitting again.',
        );
      }
    }
    final job = <String, dynamic>{
      'key': key,
      'type': type,
      'id': id,
      'scope': scope,
      'title': title,
      'body': body,
      'lines': lines,
      'saved': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      final value = jsonEncode(job);
      await storage.write(key: '$prefix$key', value: value);
      if (await storage.read(key: '$prefix$key') != value) throw invalidReply;
    } catch (_) {
      throw const ErpError(
        'Could not save this work securely. Nothing was sent.',
      );
    }
    return job;
  }

  Future<void> remove(Json job) async {
    if (job['scope'] != scope) {
      throw const ErpError('Switch back to the account that saved this work.');
    }
    try {
      await storage.delete(key: '$prefix${job["key"]}');
    } catch (_) {
      throw const ErpError(
        'Unable to clear the local copy. Check its status before retrying.',
      );
    }
  }

  Future<String> send(Json job) async {
    final access = Access(user);
    if (job['scope'] != scope) {
      throw const ErpError('Switch back to the account that saved this work.');
    }
    final body = job.object('body');
    final String id = job['id'], key = job['key'];
    final current = await api.identity();
    if (WorkStore(api, current).scope != scope ||
        current['role'] != user['role'] ||
        current['warehouseScoped'] != user['warehouseScoped']) {
      throw const ErpError(
        'Your account or permissions changed. Sign in again.',
      );
    }
    final String result;
    if (job['type'] == 'count' && access.canCount && Access(current).canCount) {
      final reply = await api.syncCount(id, body, key, user);
      if (reply['id'] != id) throw invalidReply;
      result = 'Count ${reply.label("number")} saved';
    } else if (job['type'] == 'receipt' &&
        access.canReceive &&
        Access(current).canReceive) {
      final reply = await api.receive(id, body, key);
      if (reply['number'] == null || reply.rows('receipts').isEmpty) {
        throw invalidReply;
      }
      result = '${reply.label("number")} received for inspection';
    } else {
      throw const ErpError('This account cannot send this work.');
    }
    final kind = job['type'] == 'count' ? 'count' : 'order';
    try {
      await storage.delete(
        key: '${prefix}form.$kind.${Uri.encodeComponent(id)}',
      );
    } catch (_) {
      throw ErpError(
        '$result. Could not remove the saved form. Retry this entry to clear it.',
      );
    }
    await remove(job);
    return result;
  }
}
