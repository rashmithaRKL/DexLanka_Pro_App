import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

typedef Json = Map<String, dynamic>;

class ErpError implements Exception {
  const ErpError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

const invalidReply = ErpError(
  'The ERP returned an unexpected response. Please try again.',
);

extension Fields on Json {
  String label(String name, [String fallback = '—']) {
    final value = this[name]?.toString().trim();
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
      throw ErpError(message, status);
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
      ).timeout(Duration(seconds: path == 'assistant/ask' ? 40 : 25));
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
  }) async {
    final token = await _send('auth/csrf');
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
  }) => _send(
    view.path,
    query: {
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

  Future<Json> state() => _send('state', query: {'days': '7'});
  Future<Json> sales(String from, String to) =>
      _send('pos/reports/summary', query: {'from': from, 'to': to});
  Future<Json> receipts({String search = '', String? before}) =>
      _page('pos/sales', search, before);
  Future<Json> receipt(String id) =>
      _send('pos/sales/${Uri.encodeComponent(id)}');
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
      '${kind.command}/${Uri.encodeComponent(id)}/${approve ? "approve" : kind.decline.toLowerCase()}',
      kind.document == null
          ? {'note': note}
          : approve
          ? {}
          : {'reason': note},
      key: key,
    );
    if (result['status'] is! String ||
        const ['SUBMITTED', 'PENDING'].contains(result['status'])) {
      throw invalidReply;
    }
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
  });
  final String title, singular, path, decline, declined;
  final String? document, waiting, commandPath;
  String get command => commandPath ?? path;
}

enum BusinessView {
  branches('Branch performance', 'branches/performance', 'branches'),
  valuation('Inventory valuation', 'inventory/valuation', 'warehouses'),
  profit(
    'Profit and loss',
    'accounting/statements/profit-and-loss',
    'sections',
  ),
  balance('Balance sheet', 'accounting/statements/balance-sheet', 'sections'),
  trial('Trial balance', 'accounting/trial-balance', 'items'),
  receivables(
    'Customer balances',
    'receivables/customers',
    'items',
    paged: true,
  ),
  payables('Supplier balances', 'payables/ageing', 'items'),
  waste('Waste report', 'waste/report', 'products'),
  expiry('Expiring stock', 'waste/expiry', 'items'),
  sessions(
    'Till sessions',
    'pos/sessions',
    'items',
    paged: true,
    searchable: false,
  ),
  pickups(
    'Cake and pickup orders',
    'pos/pickups/monitor',
    'items',
    paged: true,
  ),
  warehouses('Warehouses', 'inventory/warehouses', 'items'),
  products('Products and materials', 'items', 'items', paged: true),
  customers('Customers', 'partners', 'items', paged: true),
  suppliers('Suppliers', 'partners', 'items', paged: true),
  sales('Sales orders', 'sales/orders', 'items', paged: true),
  production(
    'Manufacturing orders',
    'manufacturing/orders',
    'items',
    paged: true,
  ),
  employees('Employees', 'workforce/employees', 'items', paged: true);

  const BusinessView(
    this.title,
    this.path,
    this.collection, {
    this.paged = false,
    this.searchable = true,
  });
  final String title, path, collection;
  final bool paged, searchable;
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
      BusinessView.sessions || BusinessView.pickups => reports,
    };
  }

  bool canDecide(ApprovalKind kind) =>
      !scoped &&
      (kind.document == null
          ? includes('WORKFORCE') &&
                const ['ADMIN', 'HR', 'PLANNER'].contains(user['role'])
          : includes('FINANCE') &&
                const ['ADMIN', 'FINANCE'].contains(user['role']));

  bool mayDecide(ApprovalKind kind, Json row, List<Json> policies) {
    if (!canDecide(kind)) return false;
    if (kind == ApprovalKind.leave) return row['can_decide'] == true;
    if (kind == ApprovalKind.timesheet) return row['can_approve'] == true;
    final company = row['company_id'];
    if (row['created_by'] == null ||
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
