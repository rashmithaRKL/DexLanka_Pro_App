import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api.dart';
import '../../core/device.dart';

/// What a till keeps on this device for one person: the sale being rung up, sales
/// waiting for the ERP, receipt numbers and the catalogue. Sales stay after sign-out
/// and leave only once the ERP confirmed them.
class TillStore {
  TillStore(this.api, this.user, {this.folder = getApplicationSupportDirectory})
    : scope = WorkStore(api, user).scope;
  final ErpApi api;
  final Json user;

  /// Where the catalogue goes: it is too large for the secure storage.
  final Future<Directory> Function() folder;
  final String scope;
  String get prefix => 'till.$scope.';

  static const _failed = ErpError(
    'This device could not save the sale. Nothing was recorded.',
  );

  Future<dynamic> read(String key) async {
    try {
      final text = await deviceStorage.read(key: '$prefix$key');
      return text == null ? null : jsonDecode(text);
    } catch (_) {
      throw const ErpError('Cannot read saved sales on this device.');
    }
  }

  /// Reads the value back: a sale is money, so a silent failure is not acceptable.
  Future<void> write(String key, Object value) async {
    final text = jsonEncode(value);
    try {
      await deviceStorage.write(key: '$prefix$key', value: text);
      if (await deviceStorage.read(key: '$prefix$key') != text) throw _failed;
    } catch (_) {
      throw _failed;
    }
  }

  /// Something left behind is sent again with its own key, so it does no harm.
  Future<void> remove(String key) async {
    try {
      await deviceStorage.delete(key: '$prefix$key');
    } catch (_) {}
  }

  /// The values below [key], in key order.
  Future<List<Json>> list(String key) async {
    try {
      final all = await deviceStorage.readAll();
      final keys = [
        for (final name in all.keys)
          if (name.startsWith('$prefix$key.')) name,
      ]..sort();
      return [for (final name in keys) jsonDecode(all[name]!) as Json];
    } catch (_) {
      throw const ErpError('Cannot read saved sales on this device.');
    }
  }

  /// This device's own name for its receipt numbers.
  Future<String> device() async {
    final saved = await deviceStorage.read(key: 'till.device');
    if (saved != null) return saved;
    final id =
        'till-${commandKey().replaceAll(RegExp('[^A-Za-z0-9]'), '').padRight(24, "0").substring(0, 24)}';
    await deviceStorage.write(key: 'till.device', value: id);
    return id;
  }

  Future<File> _catalogue(String register) async {
    final name = sha256.convert(utf8.encode('$scope.$register'));
    return File('${(await folder()).path}/till-$name.json');
  }

  /// The catalogue with the till it belongs to, or null.
  Future<Json?> catalogue(String register) async {
    try {
      final file = await _catalogue(register);
      if (!file.existsSync()) return null;
      return jsonDecode(file.readAsStringSync()) as Json;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCatalogue(String register, Json value) async {
    try {
      final file = await _catalogue(register);
      file.parent.createSync(recursive: true);
      File('${file.path}.new')
        ..writeAsStringSync(jsonEncode(value), flush: true)
        ..renameSync(file.path);
    } catch (_) {
      throw const ErpError('Could not save the prices on this device.');
    }
  }

  static String _number(int no) => '$no'.padLeft(12, '0');

  /// The highest receipt number used in [block], by this device or as the ERP knows.
  Future<int> lastUsed(String register, Json block) async {
    final saved = await read('counter.$register');
    return [
      block.number('first_no').toInt() - 1,
      if (block['last_used_no'] != null) block.number('last_used_no').toInt(),
      if (saved is Json && saved['block'] == block['id']) saved['used'] as int,
    ].reduce(max);
  }

  Future<void> use(String register, Json block, int no) =>
      write('counter.$register', {'block': block['id'], 'used': no});

  /// Saves a sale taken offline. The number moves first: a crash leaves a gap, which
  /// the ERP can explain, and never a number used twice.
  Future<void> keep(String register, Json block, Json sale) async {
    final int no = sale.object('body')['offlineNo'];
    await use(register, block, no);
    await write('sale.$register.${_number(no)}', sale);
  }

  /// Sales of this person waiting on this device, oldest number first.
  Future<List<Json>> waiting() => list('sale');

  String _key(Json sale) {
    final body = sale.object('body');
    return 'sale.${body["registerId"]}.${_number(body["offlineNo"])}';
  }

  static final _syncing = <String, Future<SyncResult>>{};

  /// Sends the waiting sales in order, each with the key it was saved with, so that
  /// none is recorded twice. One run at a time.
  Future<SyncResult> sync() => _syncing[scope] ??= _sync().whenComplete(() {
    _syncing.remove(scope);
  });

  Future<SyncResult> _sync() async {
    final result = SyncResult();
    for (final sale in await waiting()) {
      if (sale['refused'] != null) continue;
      try {
        final reply = await api.pos(
          'offline/sales',
          sale.object('body'),
          sale['key'],
        );
        if (!const ['POSTED', 'HELD', 'QUEUED'].contains(reply['status'])) {
          throw invalidReply;
        }
        await remove(_key(sale));
        result.sent++;
        if (reply['status'] == 'HELD' || reply['review_status'] == 'OPEN') {
          result.flagged++;
        }
      } on ErpError catch (e) {
        // No answer, an expired sign-in or a rate limit is not the sale's fault.
        if (e.unreachable || const [401, 403, 408, 429].contains(e.status)) {
          result.stopped = true;
          break;
        }
        await write(_key(sale), {...sale, 'refused': e.message});
        result.refused++;
      }
    }
    return result;
  }

  /// Puts refused sales back in line, after the cause was corrected.
  Future<void> retryRefused() async {
    for (final sale in await waiting()) {
      if (sale.remove('refused') != null) await write(_key(sale), sale);
    }
  }

  // ---------------------------------------------------------------- offline code

  /// Lets this person open the till here without the ERP, until [expires].
  Future<void> saveCode(
    String code,
    String register,
    String expires, {
    int rounds = 150000,
  }) async {
    final random = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => random.nextInt(256)));
    Json only(Json source, List<String> keys) => {
      for (final key in keys) key: source[key],
    };
    await write('code', {
      'origin': api.server.origin,
      'user': {
        ...only(user, ['id', 'name', 'role', 'kind', 'warehouseScoped']),
        'tenant': only(user.object('tenant'), ['id', 'name', 'currency']),
        'company': only(user.object('company'), ['id', 'name']),
        'entitlements': {
          'modules': ['POS'],
        },
      },
      'register': register,
      'expires': expires,
      'salt': salt,
      'rounds': rounds,
      'hash': await compute(_hash, (code, salt, rounds)),
      'failures': 0,
    });
  }

  /// The code lasts as long as the catalogue it opens.
  Future<void> extendCode(String register, String expires) async {
    final saved = await read('code');
    if (saved is Json && saved['register'] == register) {
      await write('code', {...saved, 'expires': expires});
    }
  }

  static String? codeProblem(String code) =>
      !RegExp(r'^[0-9]{6,12}$').hasMatch(code)
      ? 'Use 6 to 12 digits.'
      : RegExp(r'^(\d)\1+$').hasMatch(code) ||
            '01234567890123'.contains(code) ||
            '98765432109876'.contains(code)
      ? 'Choose a code that is harder to guess.'
      : null;

  /// People who can open the till on this device without the ERP.
  static Future<List<Json>> offlinePeople(ErpApi api) async {
    try {
      final all = await deviceStorage.readAll();
      return [
        for (final entry in all.entries)
          if (entry.key.startsWith('till.') && entry.key.endsWith('.code'))
            if (jsonDecode(entry.value) case final Json saved
                when saved['origin'] == api.server.origin)
              saved,
      ];
    } catch (_) {
      return [];
    }
  }

  /// Checks [code]. Five wrong codes lock it until the next sign-in.
  Future<void> unlock(String code) async {
    final saved = await read('code');
    if (saved is! Json) throw const ErpError('Sign in with your password.');
    if (!DateTime.parse(saved['expires']).isAfter(DateTime.now())) {
      throw const ErpError(
        'The saved prices are more than a day old. Sign in to refresh them.',
      );
    }
    final int failures = saved['failures'];
    const locked = ErpError('Too many wrong codes. Sign in to set a new one.');
    if (failures >= 5) throw locked;
    // Counted before the check, so closing the app does not give a free guess.
    await write('code', {...saved, 'failures': failures + 1});
    final hash = await compute(_hash, (
      code,
      saved['salt'] as String,
      saved['rounds'] as int,
    ));
    if (hash != saved['hash']) {
      if (failures + 1 >= 5) throw locked;
      throw const ErpError('This code is not correct.');
    }
    await write('code', {...saved, 'failures': 0});
  }
}

class SyncResult {
  int sent = 0, flagged = 0, refused = 0;

  /// The ERP stopped answering. The rest waits for the next run.
  bool stopped = false;

  String get message => [
    if (sent == 1)
      '1 offline sale sent'
    else if (sent > 1)
      '$sent offline sales sent',
    if (flagged > 0) '$flagged for a manager to check',
    if (refused > 0) '$refused refused and kept on this device',
  ].join(' · ');
}

/// PBKDF2 with SHA-256, one block.
String _hash((String, String, int) input) {
  final (code, salt, rounds) = input;
  final mac = Hmac(sha256, utf8.encode(code));
  var block = mac.convert([...base64Decode(salt), 0, 0, 0, 1]).bytes;
  final out = Uint8List.fromList(block);
  for (var i = 1; i < rounds; i++) {
    block = mac.convert(block).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= block[j];
    }
  }
  return base64Encode(out);
}
