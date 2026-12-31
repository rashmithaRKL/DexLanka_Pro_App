import 'package:flutter/material.dart';

import 'app.dart';
import 'erp/core/crash.dart';
import 'erp/features/session/connected_app.dart';

void main() {
  const preview = bool.fromEnvironment('DEXLANKA_PREVIEW');
  WidgetsFlutterBinding.ensureInitialized();
  if (!preview) startCrashReports();
  runApp(preview ? const DexLankaApp() : const ConnectedApp());
}
