// Sends one test report to Firebase, to prove that crash reporting is connected.
// flutter run -t tool/crash_check.dart. Never used by main.dart.
import 'package:dexlanka_pro/erp/core/crash.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await startCrashReports(force: true);
  var result = 'Sent';
  try {
    await FirebaseCrashlytics.instance.recordError(
      crashText(StateError('Crash reporting check')),
      StackTrace.current,
      fatal: true,
    );
    await FirebaseCrashlytics.instance.sendUnsentReports();
  } catch (e) {
    result = 'Failed: $e';
  }
  runApp(
    MaterialApp(
      home: Scaffold(body: Center(child: Text(result))),
    ),
  );
}
