import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

typedef Json = Map<String, dynamic>;

class ErpError implements Exception {
  const ErpError(
    this.message, [
    this.status,
    this.data = const {},
    this.sent = true,
  ]);
  final String message;
  final int? status;

  /// What the ERP added to a refusal, such as the approvals a sale needs.
  final Json data;

  /// False when a command certainly never left this device.
  final bool sent;

  /// No usable answer: the command may or may not have been recorded.
  bool get unreachable => status == null || status! >= 500;
  @override
  String toString() => message;
}

const invalidReply = ErpError(
  'The ERP returned an unexpected response. Please try again.',
);

extension Fields on Json {
  String label(String name, [String fallback = '—']) {
    final raw = this[name];
    // Whole quantities arrive as 2000.0.
    final value =
        (raw is double && raw == raw.truncateToDouble() && raw.abs() < 1e15
                ? raw.toInt()
                : raw)
            ?.toString()
            .trim();
    return value == null || value.isEmpty ? fallback : value;
  }

  Json object(String name) =>
      this[name] is Json ? this[name] as Json : throw invalidReply;
  List<Json> rows(String name) {
    final list = this[name];
    if (list is! List || !list.every((item) => item is Json)) {
      throw invalidReply;
    }
    return list.cast<Json>();
  }

  num number(String key) {
    final value = num.tryParse('${this[key]}');
    if (value == null || !value.isFinite) throw invalidReply;
    return value;
  }
}

String commandKey() {
  final random = Random.secure();
  return base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
}

/// One instance per sign-in. Only an opted-in, device-protected session may be restored.
class ErpApi {
  ErpApi({
    String origin = const String.fromEnvironment(
      'ERP_ORIGIN',
      defaultValue: 'https://erp.dexlanka.com',
    ),
  }) : server = Uri.parse(origin) {
    final local = const ['127.0.0.1', 'localhost', '::1'].contains(server.host);
    if ((server.scheme != 'https' && !(local && server.scheme == 'http')) ||
        server.host.isEmpty ||
        server.userInfo.isNotEmpty ||
        server.hasQuery ||
        server.hasFragment ||
        (server.path != '' && server.path != '/')) {
      throw ArgumentError(
        'ERP_ORIGIN must be an HTTPS origin or local loopback server.',
      );
    }
  }
  final Uri server;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  final _cookies = <String, Cookie>{};
  bool _closed = false;
  void Function()? onExpired;

  void close() {
    _closed = true;
    onExpired = null;
    _cookies.clear();
    _client.close(force: true);
  }

  Future<Json> _exchange(
    String path, {
    Map<String, String>? query,
    String? body,
    bool form = false,
    Json? csrf,
    Json? owner,
    String? key,
  }) async {
    if (_closed) throw const ErpError('Sign in again.');
    final uri = server.replace(path: '/api/$path', queryParameters: query);
    final request = await _client.openUrl(body == null ? 'GET' : 'POST', uri);
    request.followRedirects = false;
    request.headers.set('Accept', 'application/json');
    request.cookies.addAll(_cookies.values);
    if (body != null) {
      request.headers.set(csrf!['headerName'], csrf['token']);
      if (owner != null) {
        request.headers.set(
          'X-Dex-Queue-Tenant',
          Uri.encodeComponent(owner.object('tenant')['id']),
        );
        request.headers.set(
          'X-Dex-Queue-User',
          Uri.encodeComponent(owner['id']),
        );
      }
      if (key != null) request.headers.set('Idempotency-Key', key);
      request.headers.contentType = form
          ? ContentType(
              'application',
              'x-www-form-urlencoded',
              charset: 'utf-8',
            )
          : ContentType.json;
      request.add(utf8.encode(body));
    }
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    if (_closed) throw const ErpError('Sign in again.');
    for (final cookie in response.cookies) {
      if (cookie.value.isEmpty ||
          cookie.maxAge == 0 ||
          (cookie.expires?.isBefore(DateTime.now()) ?? false)) {
        _cookies.remove(cookie.name);
      } else if (!cookie.secure || uri.scheme == 'https') {
        _cookies[cookie.name] = cookie;
      }
    }
    final status = response.statusCode;
    if (status == 401 && path != 'auth/login') {
      onExpired?.call();
      throw const ErpError('Your session ended. Sign in again.', 401);
    }
    if (status == 204) return {};
    final data =
        const [
              'json',
              'problem+json',
            ].contains(response.headers.contentType?.subType) &&
            raw.isNotEmpty
        ? jsonDecode(raw)
        : null;
    if (status < 200 || status >= 300) {
      final message = switch (status) {
        401 => 'Check your email and password.',
        429 => 'Too many attempts. Please wait before trying again.',
        >= 500 => 'The ERP is temporarily unavailable.',
        _ =>
          data is Json
              ? data.label(
                  'message',
                  data.label('detail', 'Request declined by the ERP.'),
                )
              : 'Request declined by the ERP.',
      };
      throw ErpError(message, status, data is Json ? data : const {});
    }
    if (data is! Json) throw invalidReply;
    return data;
  }

  Future<Json> _send(
    String path, {
    Map<String, String>? query,
    String? body,
    bool form = false,
    Json? csrf,
    Json? owner,
    String? key,
    int wait = 25,
  }) async {
    try {
      return await _exchange(
        path,
        query: query,
        body: body,
        form: form,
        csrf: csrf,
        owner: owner,
        key: key,
      ).timeout(Duration(seconds: path == 'assistant/ask' ? 40 : wait));
    } on TimeoutException {
      if (!path.startsWith('auth/') || path == 'auth/csrf') {
        throw const ErpError(
          'The ERP timed out. Check the latest status before retrying.',
        );
      }
      // A late response may rotate the session cookie. Retire this client.
      onExpired?.call();
      close();
      throw const ErpError(
        'The ERP timed out. Sign in again and check the latest status.',
      );
    } on IOException {
      throw const ErpError(
        'Could not reach the ERP. Check your connection and try again.',
      );
    } on FormatException {
      throw invalidReply;
    }
  }

  Future<Json> _post(
    String path,
    Json data, {
    String? key,
    Json? owner,
    bool form = false,
    int wait = 25,
  }) async {
    final Json token;
    try {
      token = await _send('auth/csrf', wait: wait < 10 ? wait : 10);
    } on ErpError catch (e) {
      throw ErpError(e.message, e.status, e.data, false);
    }
    if (!const [
          'x-csrf-token',
          'x-xsrf-token',
        ].contains(token['headerName']?.toString().toLowerCase()) ||
        token['token'] is! String ||
        token['token'].isEmpty) {
      throw invalidReply;
    }
    return _send(
      path,
      body: form ? Uri(queryParameters: data).query : jsonEncode(data),
      form: form,
      csrf: token,
      owner: owner,
      key: key,
      wait: wait,
    );
  }

  // Spring session only. Never cache credentials, MFA codes or the CSRF token.
  String get sessionCookie {
    for (final name in ['JSESSIONID', 'SESSION']) {
      final cookie = _cookies[name];
      if (cookie != null && server.scheme == 'https') {
        return jsonEncode([server.origin, name, cookie.value]);
      }
    }
    throw const ErpError('No eligible session. Sign in with your password.');
  }

  Future<Json> restore(String saved) async {
    final value = jsonDecode(saved);
    if (server.scheme != 'https' ||
        value is! List ||
        value.length != 3 ||
        value.first != server.origin ||
        !['JSESSIONID', 'SESSION'].contains(value[1]) ||
        value.last is! String ||
        _cookies.isNotEmpty) {
      throw const ErpError('Sign in again with your password.');
    }
    _cookies[value[1]] = Cookie(value[1], value.last)..secure = true;
    try {
      return await identity();
    } catch (_) {
      _cookies.clear();
      rethrow;
    }
  }

  Future<Json> login(String email, String password) async {
    final result = await _post('auth/login', {
      'email': email.trim(),
      'password': password,
    }, form: true);
    if (result['authenticated'] != true) throw invalidReply;
    return result;
  }

  Future<Json> verify(String code) =>
      _post('auth/mfa/verify', {'code': code.trim()});
  Future<Json> identity() => _send('auth/me');

  /// The ERP ends this person's other sessions and keeps this one.
  Future<Json> changePassword(String current, String next, String key) => _post(
    'auth/password',
    {'currentPassword': current, 'newPassword': next},
    key: key,
  );
  Future<Json> switchTo(String scope, String id) async {
    if (scope != 'company' && scope != 'workspace') {
      throw ArgumentError.value(scope);
    }
    await _post('auth/$scope', {scope: id});
    return identity();
  }

  Future<void> logout() async {
    try {
      await _post('auth/logout', {});
    } finally {
      close();
    }
  }

  Future<Json> browse(
    BusinessView view, {
    String search = '',
    String? cursor,
    String? from,
    String? to,
    Json? branch,
    bool openOnly = false,
  }) => _send(
    view.path,
    query: {
      if (view == BusinessView.plans)
        'active': openOnly ? 'true' : 'all'
      else if (openOnly)
        'status': ?view.open,
      if (branch != null)
        if (view == BusinessView.tillSales)
          'branchId': branch.label('id')
        else
          'warehouseId': branch.label('stock_warehouse_id'),
      if (view.period == Period.range) ...{'from': ?from, 'to': ?to},
      if (view.period == Period.asOf) 'asOf': ?to,
      if (view == BusinessView.suppliers) 'type': 'SUPPLIER',
      if (view == BusinessView.customers) 'type': 'CUSTOMER',
      if (view.paged) ...{
        'limit': '25',
        if (view.searchable && search.trim().isNotEmpty) 'q': search.trim(),
        if (cursor != null)
          (const [BusinessView.products, BusinessView.pickups].contains(view)
                  ? 'after'
                  : 'before'):
              cursor,
      },
    },
  );

  Future<Json> detail(BusinessView view, String id) =>
      _send('${view.detailPath!}/${Uri.encodeComponent(id)}');

  /// Accepts a till count outside the allowed difference, optionally recounted.
  Future<void> reviewSession(String id, Json body, String key) async {
    final result = await _post(
      'pos/sessions/${Uri.encodeComponent(id)}/review',
      body,
      key: key,
    );
    if (result['status'] != 'CLOSED') throw invalidReply;
  }

  /// Sends one command on a record. The ERP answers with the changed record.
  Future<Json> _command(String path, Json body, String key) async {
    final result = await _post(path, body, key: key);
    if (result['id'] is! String) throw invalidReply;
    return result;
  }

  Future<Json> draftOrder(Json body, String key) =>
      _command('purchases/orders', body, key);
  Future<Json> submitOrder(String id, String key) =>
      _command('purchases/orders/${Uri.encodeComponent(id)}/submit', {}, key);
  Future<Json> inspection(String id) =>
      _send('quality/inspections/${Uri.encodeComponent(id)}/plan');
  Future<Json> inspect(String id, Json body, String key) =>
      _command('quality/${Uri.encodeComponent(id)}/inspect', body, key);
  Future<Json> machines() => _send('maintenance/machines');
  Future<Json> workOrder(String id) =>
      _send('maintenance/work-orders/${Uri.encodeComponent(id)}');
  Future<Json> requestRepair(Json body, String key) =>
      _command('maintenance/work-orders', body, key);

  /// Active users who can be given maintenance work.
  Future<Json> technicians() => _send('maintenance/technicians');
  Future<Json> spareParts() => _send('maintenance/spare-parts');

  /// [action] is approve, schedule, start, progress, labour, parts, complete, cancel
  /// or `parts/<movement>/return`.
  Future<Json> repair(String id, String action, Json body, String key) =>
      _command(
        'maintenance/work-orders/${Uri.encodeComponent(id)}/$action',
        body,
        key,
      );
  Future<Json> reportDowntime(Json body, String key) =>
      _command('maintenance/downtime', body, key);
  Future<Json> closeDowntime(String id, Json body, String key) => _command(
    'maintenance/downtime/${Uri.encodeComponent(id)}/close',
    body,
    key,
  );

  /// Replaces a closed event by a corrected one, or withdraws it.
  Future<Json> correctDowntime(String id, Json body, String key) => _command(
    'maintenance/downtime/${Uri.encodeComponent(id)}/correct',
    body,
    key,
  );
  Future<Json> plan(String id) =>
      _send('maintenance/plans/${Uri.encodeComponent(id)}');
  Future<Json> savePlan(String? id, Json body, String key) => _command(
    id == null
        ? 'maintenance/plans'
        : 'maintenance/plans/${Uri.encodeComponent(id)}',
    body,
    key,
  );

  /// Creates the work orders of plans due in the next [days].
  Future<Json> generateWork(int days, String key) async {
    final result = await _post('maintenance/plans/generate', {
      'horizonDays': days,
    }, key: key);
    result.rows('created');
    return result;
  }

  Future<Json> readMeter(String machineId, Json body, String key) async {
    final result = await _post(
      'maintenance/machines/${Uri.encodeComponent(machineId)}/meter',
      body,
      key: key,
    );
    if (result['machineId'] != machineId) throw invalidReply;
    return result;
  }

  Future<Json> workCenters() => _send('operations/work-centers');
  Future<Json> workQueue(String machineId) =>
      _send('operations/queue', query: {'machineId': machineId, 'limit': '50'});
  Future<Json> operation(String id) =>
      _send('operations/${Uri.encodeComponent(id)}');

  /// [action] is start, pause, resume, setup-done, report or finish.
  Future<Json> operate(String id, String action, Json body, String key) =>
      _command('operations/${Uri.encodeComponent(id)}/$action', body, key);

  Future<Json> myWork() => _send('workforce/me');
  Future<Json> timesheet(String employeeId, String week) => _send(
    'workforce/timesheets/${Uri.encodeComponent(employeeId)}',
    query: {'week': week},
  );
  Future<Json> leaveTypes() => _send('workforce/leave/types');
  Future<Json> clockIn(String key) =>
      _command('workforce/attendance/clock-in', {}, key);
  Future<Json> clockOut(String id, int breakMinutes, String key) => _command(
    'workforce/attendance/${Uri.encodeComponent(id)}/clock-out',
    {'breakMinutes': breakMinutes},
    key,
  );
  Future<Json> submitTimesheet(String employeeId, String week, String key) =>
      _command('workforce/timesheets/submit', {
        'employeeId': employeeId,
        'weekStart': week,
      }, key);
  Future<Json> requestLeave(Json body, String key) =>
      _command('workforce/leave/requests', body, key);
  Future<Json> cancelLeave(String id, String key) => _command(
    'workforce/leave/requests/${Uri.encodeComponent(id)}/cancel',
    {},
    key,
  );

  Future<Json> state() => _send('state', query: {'days': '7'});
  Future<Json> sales(String from, String to) =>
      _send('pos/reports/summary', query: {'from': from, 'to': to});
  Future<Json> receipts({String search = '', String? before}) =>
      _page('pos/sales', search, before);
  Future<Json> receipt(String id) =>
      _send('pos/sales/${Uri.encodeComponent(id)}');

  /// Records one more copy and answers the receipt to print. The same [key] does not
  /// count it twice.
  Future<Json> reprint(String id, String reason, String key) async {
    final result = await _post('pos/sales/${Uri.encodeComponent(id)}/reprint', {
      'reason': reason,
    }, key: key);
    if (result.object('sale')['id'] != id || result['copy'] != true) {
      throw invalidReply;
    }
    return result;
  }

  /// Short waits: a till that gets no answer sells offline instead.
  static const _tillWait = 8;

  /// Registers, the open shift, payment methods, quick keys and held sales.
  Future<Json> till([String? register]) =>
      _send('pos/till', query: {'registerId': ?register}, wait: _tillWait);

  /// Everything this device needs to sell on [register], online or offline.
  Future<Json> tillPack(String register, String device) => _send(
    'pos/offline/pack',
    query: {'registerId': register, 'deviceId': device},
  );
  Future<Json> tillScan(String register, String code) => _send(
    'pos/scan',
    query: {'registerId': register, 'code': code},
    wait: _tillWait,
  );
  Future<Json> approvers(String register) =>
      _send('pos/approvers', query: {'registerId': register}, wait: _tillWait);
  Future<Json> quote(String register, Json cart) => _post(
    'pos/registers/${Uri.encodeComponent(register)}/quote',
    cart,
    wait: _tillWait,
  );

  /// One till command below `pos/`, such as `sales` or `sessions/<id>/close`.
  Future<Json> pos(String path, Json body, String key) =>
      _post('pos/$path', body, key: key);

  /// Whether the ERP answers at all. Needs no sign-in.
  Future<bool> answers() async {
    try {
      await _send('auth/csrf', wait: _tillWait);
      return true;
    } on ErpError catch (e) {
      return !e.unreachable;
    }
  }

  Future<Json> lots({String search = '', String? before}) =>
      _page('inventory/lots', search, before);
  Future<Json> orders({
    String search = '',
    String? before,
    String status = 'all',
  }) => _page('purchases/orders', search, before, status);
  Future<Json> _page(
    String path,
    String search,
    String? before, [
    String? status,
  ]) => _send(
    path,
    query: {
      'limit': '30',
      if (search.trim().isNotEmpty) 'q': search.trim(),
      if (before != null) 'before': before,
      if (status != null) 'status': status,
    },
  );
  Future<Json> order(String id) =>
      _send('purchases/orders/${Uri.encodeComponent(id)}');
  Future<Json> barcode(String code) =>
      _send('items/by-barcode', query: {'code': code.trim()});
  Future<Json> assistantSettings() => _send('assistant/settings');
  Future<Json> ask(
    String question,
    List<Json> history,
    String? contextQuestion,
  ) => _post('assistant/ask', {
    'question': question,
    'page': '/',
    'history': history,
    if (contextQuestion != null) 'contextQuestion': contextQuestion,
  });
  Future<Json> warehouses() => _send('inventory/warehouses');
  Future<Json> branches() => _send('branches');
  Future<Json> branchStock(String id) =>
      _send('branches/stock', query: {'branchId': id});
  Future<Json> transfers(bool branch, {String? before}) => branch
      ? _send('branches/transfers', query: {'status': 'open', 'limit': '100'})
      : _page('inventory/transfers', '', before, 'DRAFT');
  Future<Json> transfer(bool branch, String id) => _send(
    '${branch ? "branches" : "inventory"}/transfers/${Uri.encodeComponent(id)}',
  );
  Future<Json> serials(String id) =>
      _send('serials/transfers/${Uri.encodeComponent(id)}');
  Future<Json> assignSerials(String id, Json body, String key) =>
      _post('serials/transfers/${Uri.encodeComponent(id)}', body, key: key);
  Future<Json> createTransfer(bool branch, Json body, String key) =>
      _post('${branch ? "branches" : "inventory"}/transfers', body, key: key);
  Future<Json> move(
    bool branch,
    String id,
    String action,
    Json body,
    String key,
  ) {
    if (!(branch ? ['dispatch', 'receive', 'cancel'] : ['post', 'cancel'])
        .contains(action)) {
      throw ArgumentError.value(action);
    }
    return _post(
      '${branch ? "branches" : "inventory"}/transfers/${Uri.encodeComponent(id)}/$action',
      body,
      key: key,
    );
  }

  Future<Json> counts({String? before}) =>
      _page('inventory/counts', '', before, 'COUNTING');
  Future<Json> count(String id) =>
      _send('inventory/counts/${Uri.encodeComponent(id)}');
  Future<Json> startCount(Json body, String key) =>
      _post('inventory/counts', body, key: key);
  Future<Json> submitCount(String id, String key) =>
      _post('inventory/counts/${Uri.encodeComponent(id)}/submit', {}, key: key);
  Future<Json> syncCount(String id, Json body, String key, Json user) => _post(
    'inventory/counts/${Uri.encodeComponent(id)}/entries',
    body,
    key: key,
    owner: user,
  );
  Future<Json> receive(String id, Json body, String key) => _post(
    'purchases/orders/${Uri.encodeComponent(id)}/receipts',
    body,
    key: key,
  );
  static const pendingLimit = 50;
  Future<Json> pending(ApprovalKind kind) => _send(
    kind.path,
    query: {
      'limit': '$pendingLimit',
      if (kind.waiting != null) 'status': kind.waiting!,
    },
  );
  Future<void> decide(
    ApprovalKind kind,
    String id, {
    required bool approve,
    required String note,
    required String key,
  }) async {
    final result = await _post(
      '${kind.command}/${Uri.encodeComponent(id)}/${approve ? kind.approval : kind.decline!.toLowerCase()}',
      kind.document == null
          ? {'note': note}
          : approve
          ? {}
          : {'reason': note},
      key: key,
    );
    if (result['status'] is! String ||
        const [
          'SUBMITTED',
          'PENDING',
          'APPROVAL_REQUIRED',
        ].contains(result['status']) ||
        (approve && result['status'] == 'DRAFT')) {
      throw invalidReply;
    }
  }

  /// Closes a waiting document for good.
  Future<void> cancelDocument(ApprovalKind kind, String id, String key) async {
    final result = await _post(
      '${kind.command}/${Uri.encodeComponent(id)}/${kind.cancel!}',
      {},
      key: key,
    );
    if (result['status'] != 'CANCELLED') throw invalidReply;
  }

  Future<Json> policies() => _send('approval-policies');
  Future<void> approve(String id, String key) async {
    final result = await _post(
      'purchases/orders/${Uri.encodeComponent(id)}/approve',
      {},
      key: key,
    );
    if (result['status'] != 'APPROVED') throw invalidReply;
  }
}

/// A document waiting for a second person. [document] names the approval policy
/// of the finance documents; supervisors decide leave and timesheets.
enum ApprovalKind {
  payment(
    'Supplier payments',
    'payment',
    'payables/payments',
    document: 'SUPPLIER_PAYMENT',
  ),
  supplierWriteOff(
    'Supplier write-offs',
    'write-off',
    'payables/write-offs',
    document: 'SUPPLIER_WRITE_OFF',
  ),
  customerWriteOff(
    'Customer write-offs',
    'write-off',
    'receivables/write-offs',
    document: 'CUSTOMER_WRITE_OFF',
  ),
  journal(
    'Manual journals',
    'journal',
    'accounting/journals',
    document: 'MANUAL_JOURNAL',
  ),
  adjustment(
    'Stock adjustments',
    'stock adjustment',
    'inventory/adjustments',
    document: 'STOCK_ADJUSTMENT',
    waiting: 'APPROVAL_REQUIRED',
    decline: null,
    cancel: 'cancel',
    effect: 'Approving changes the stock and posts its value to the ledger.',
  ),
  production(
    'Manufacturing orders',
    'manufacturing order',
    'manufacturing/orders',
    document: 'MANUFACTURING_ORDER',
    commandPath: 'manufacturing',
    approval: 'actions/approve',
    waiting: 'DRAFT',
    decline: null,
    cancel: 'actions/cancel',
    effect: 'Approving lets the factory reserve materials for this order.',
  ),
  leave(
    'Leave requests',
    'leave',
    'workforce/leave/requests',
    waiting: 'PENDING',
    decline: 'Reject',
    declined: 'rejected',
  ),
  timesheet(
    'Timesheets',
    'timesheet',
    'workforce/timesheets/awaiting',
    commandPath: 'workforce/timesheets',
    waiting: null,
  );

  const ApprovalKind(
    this.title,
    this.singular,
    this.path, {
    this.document,
    this.waiting = 'SUBMITTED',
    this.decline = 'Return',
    this.declined = 'returned',
    this.commandPath,
    this.approval = 'approve',
    this.effect = 'Approving posts this to the ledger.',
    this.cancel,
  });
  final String title, singular, path, declined, approval, effect;

  /// [decline] is null when the ERP has no way to send the document back.
  final String? document, waiting, commandPath, decline;

  /// The step that cancels the document, open to everyone who sees the list.
  final String? cancel;
  String get command => commandPath ?? path;
}

/// The dates a report accepts. Without them the ERP uses its own default period.
enum Period { none, range, asOf }

enum BusinessView {
  tillSales(
    'Till sales by day',
    'pos/reports/summary',
    'days',
    period: Period.range,
  ),
  branches(
    'Branch performance',
    'branches/performance',
    'branches',
    period: Period.range,
  ),
  valuation('Inventory valuation', 'inventory/valuation', 'warehouses'),
  profit(
    'Profit and loss',
    'accounting/statements/profit-and-loss',
    'sections',
    period: Period.range,
  ),
  balance(
    'Balance sheet',
    'accounting/statements/balance-sheet',
    'sections',
    period: Period.asOf,
  ),
  trial(
    'Trial balance',
    'accounting/trial-balance',
    'items',
    period: Period.range,
  ),
  receivables(
    'Customer balances',
    'receivables/customers',
    'items',
    paged: true,
    period: Period.asOf,
  ),
  payables(
    'Supplier balances',
    'payables/ageing',
    'items',
    period: Period.asOf,
  ),
  waste('Waste report', 'waste/report', 'products', period: Period.range),
  expiry('Expiring stock', 'waste/expiry', 'items'),
  sessions(
    'Till sessions',
    'pos/sessions',
    'items',
    paged: true,
    searchable: false,
    detailPath: 'pos/sessions',
  ),
  pickups(
    'Cake and pickup orders',
    'pos/pickups/monitor',
    'items',
    paged: true,
  ),
  warehouses('Warehouses', 'inventory/warehouses', 'items'),
  products(
    'Products and materials',
    'items',
    'items',
    paged: true,
    detailPath: 'items',
  ),
  customers(
    'Customers',
    'partners',
    'items',
    paged: true,
    detailPath: 'partners',
  ),
  suppliers(
    'Suppliers',
    'partners',
    'items',
    paged: true,
    detailPath: 'partners',
  ),
  sales(
    'Sales orders',
    'sales/orders',
    'items',
    paged: true,
    detailPath: 'sales/orders',
  ),
  reorder('Reorder suggestions', 'purchases/reorder-suggestions', 'groups'),
  inspections(
    'Quality inspections',
    'quality/inspections',
    'items',
    paged: true,
  ),
  nonconformances('Quality problems', 'quality/ncrs', 'items', paged: true),
  maintenance(
    'Maintenance work',
    'maintenance/work-orders',
    'items',
    paged: true,
  ),
  downtime(
    'Machine downtime',
    'maintenance/downtime',
    'items',
    paged: true,
    searchable: false,
  ),
  plans(
    'Maintenance plans',
    'maintenance/plans',
    'items',
    paged: true,
    searchable: false,
  ),
  machines('Machines and meters', 'maintenance/machines', 'items'),
  production(
    'Manufacturing orders',
    'manufacturing/orders',
    'items',
    paged: true,
    detailPath: 'manufacturing',
  ),
  employees('Employees', 'workforce/employees', 'items', paged: true);

  const BusinessView(
    this.title,
    this.path,
    this.collection, {
    this.paged = false,
    this.searchable = true,
    this.period = Period.none,
    this.detailPath,
  });
  final Period period;
  final String? detailPath;
  final String title, path, collection;
  final bool paged, searchable;

  /// The status of records that still need work, on lists that can show only those.
  String? get open => switch (this) {
    inspections => 'PENDING',
    nonconformances || maintenance || downtime => 'OPEN',
    plans => 'ACTIVE',
    _ => null,
  };

  /// The ERP can narrow these to one branch.
  bool get byBranch => const [tillSales, waste, expiry].contains(this);
}

/// Presentation only. Every read and command remains authorized by the server.
class Access {
  Access(this.user);
  final Json user;

  bool includes(String module) {
    final grants = user['entitlements'];
    return grants is Json &&
        grants['modules'] is List &&
        grants['modules'].contains(module);
  }

  bool canBrowse(BusinessView view) {
    if (scoped || user['role'] == 'CASHIER') return false;
    final salesTeam = stockWriter || user['role'] == 'SALES';
    return switch (view) {
      BusinessView.products => stockWriter,
      BusinessView.customers || BusinessView.suppliers => salesTeam,
      BusinessView.warehouses => inventory && includes('WAREHOUSE'),
      BusinessView.sales => salesTeam && includes('SALES_PROCUREMENT'),
      BusinessView.production => includes('MANUFACTURING'),
      BusinessView.employees => includes('WORKFORCE'),
      BusinessView.branches =>
        inventory && (salesTeam || user['role'] == 'FINANCE'),
      BusinessView.valuation => inventory && stockWriter,
      BusinessView.profit || BusinessView.balance || BusinessView.trial =>
        includes('FINANCE') &&
            const ['ADMIN', 'FINANCE'].contains(user['role']),
      BusinessView.receivables =>
        includes('FINANCE') &&
            const ['ADMIN', 'FINANCE', 'SALES'].contains(user['role']),
      BusinessView.payables =>
        includes('FINANCE') && (stockWriter || user['role'] == 'FINANCE'),
      BusinessView.waste || BusinessView.expiry =>
        inventory &&
            const [
              'ADMIN',
              'SALES',
              'PLANNER',
              'FINANCE',
            ].contains(user['role']),
      BusinessView.sessions || BusinessView.tillSales => reports,
      // The ERP keeps the order monitor from finance.
      BusinessView.pickups => reports && user['role'] != 'FINANCE',
      BusinessView.reorder => orders,
      BusinessView.inspections ||
      BusinessView.nonconformances => includes('QUALITY'),
      BusinessView.maintenance ||
      BusinessView.downtime ||
      BusinessView.plans ||
      BusinessView.machines =>
        includes('MAINTENANCE') &&
            const [
              'ADMIN',
              'PLANNER',
              'MAINTENANCE',
              'OPERATOR',
              'VIEWER',
            ].contains(user['role']),
    };
  }

  bool canDecide(ApprovalKind kind) =>
      !scoped &&
      switch (kind) {
        ApprovalKind.leave || ApprovalKind.timesheet =>
          includes('WORKFORCE') &&
              const ['ADMIN', 'HR', 'PLANNER'].contains(user['role']),
        ApprovalKind.adjustment => inventory && stockWriter,
        ApprovalKind.production =>
          includes('MANUFACTURING') &&
              const ['ADMIN', 'PLANNER'].contains(user['role']),
        _ =>
          includes('FINANCE') &&
              const ['ADMIN', 'FINANCE'].contains(user['role']),
      };

  bool mayDecide(ApprovalKind kind, Json row, List<Json> policies) {
    if (!canDecide(kind)) return false;
    if (kind == ApprovalKind.leave) return row['can_decide'] == true;
    if (kind == ApprovalKind.timesheet) return row['can_approve'] == true;
    final company = row['company_id'];
    if (row['can_approve'] == false ||
        row['created_by'] == null ||
        const [
          'created_by',
          'submitted_by',
          'updated_by',
        ].any((field) => row[field] == user['id']) ||
        (company != null && company != user.object('company')['id'])) {
      return false;
    }
    return user['role'] == 'ADMIN' || _approver(kind.document!, policies);
  }

  bool _approver(String document, List<Json> policies) => policies.any(
    (policy) =>
        policy['documentType'] == document &&
        policy['approverRoles'] is List &&
        policy['approverRoles'].contains(user['role']),
  );

  bool get scoped => user['warehouseScoped'] == true;
  bool get inventory => includes('INVENTORY') && user['role'] != 'CASHIER';
  bool get stockWriter =>
      const ['ADMIN', 'PLANNER', 'WAREHOUSE'].contains(user['role']);
  bool get canCount => inventory && stockWriter;
  bool get scan => !scoped && stockWriter;
  bool get canReceive => orders && user['role'] != 'PLANNER';
  bool get warehouseTransfers => !scoped && canCount && includes('WAREHOUSE');
  bool get branchTransfers =>
      !scoped && inventory && (stockWriter || user['role'] == 'SALES');
  bool get assistant => !scoped && user['role'] != 'CASHIER';
  bool get orders =>
      !scoped &&
      includes('SALES_PROCUREMENT') &&
      const ['ADMIN', 'PLANNER', 'WAREHOUSE'].contains(user['role']);
  bool get receipts =>
      !scoped &&
      includes('POS') &&
      const ['ADMIN', 'SALES', 'FINANCE', 'CASHIER'].contains(user['role']);
  bool _oneOf(List<String> roles) =>
      user['role'] == 'ADMIN' || roles.contains(user['role']);
  bool get inspects =>
      canBrowse(BusinessView.inspections) && _oneOf(['QUALITY']);
  bool get reportsProblems =>
      canBrowse(BusinessView.maintenance) &&
      _oneOf(['OPERATOR', 'PLANNER', 'MAINTENANCE']);
  bool get plansRepairs => reportsProblems && _oneOf(['PLANNER']);
  bool get repairs => reportsProblems && _oneOf(['MAINTENANCE']);
  bool get operates =>
      canBrowse(BusinessView.production) && _oneOf(['OPERATOR', 'PLANNER']);
  bool get mayOverrideSkill => _oneOf(['PLANNER']);
  bool get myTime =>
      !scoped && includes('WORKFORCE') && user['role'] != 'CASHIER';
  bool get canReprint => receipts && user['role'] != 'FINANCE';

  /// Sells at a till. A cashier only reaches the registers assigned to them.
  bool get sells => canReprint;
  bool get reports => receipts && user['role'] != 'CASHIER';
  bool mayApprove(Json order, List<Json> policies) {
    if (!orders ||
        order['status'] != 'SUBMITTED' ||
        order['created_by'] == null ||
        order['submitted_by'] == null ||
        order['created_by'] == user['id'] ||
        order['submitted_by'] == user['id'] ||
        order['total'] == null ||
        order['company_id'] != user.object('company')['id']) {
      return false;
    }
    return user['role'] == 'ADMIN' || _approver('PURCHASE_ORDER', policies);
  }
}
