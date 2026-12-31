import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import 'api.dart';

/// Reports unexpected failures of released builds to the owner's Firebase project.
/// Nothing is sent from debug builds, and the app opens the same when it fails.
Future<void> startCrashReports({bool force = false}) async {
  if (!kReleaseMode && !force) return;
  try {
    await Firebase.initializeApp();
    final reports = FirebaseCrashlytics.instance;
    await reports.setCrashlyticsCollectionEnabled(true);
    final show = FlutterError.onError;
    FlutterError.onError = (details) {
      show?.call(details);
      unawaited(_send(reports, details.exception, details.stack));
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(_send(reports, error, stack));
      return true;
    };
  } catch (_) {
    // Reporting is extra; signing in and working must not depend on it.
  }
}

Future<void> _send(
  FirebaseCrashlytics reports,
  Object error,
  StackTrace? stack,
) async {
  final text = crashText(error);
  if (text == null) return;
  try {
    await reports.recordError(text, stack, printDetails: false);
  } catch (_) {
    // Nothing to add when the report itself fails.
  }
}

/// What a report says about [error], or null for messages the app shows itself.
/// Exceptions can quote what the server sent, so only their kind is reported.
String? crashText(Object error) => switch (error) {
  ErpError() => null,
  FlutterError() => 'FlutterError: ${error.message.split("\n").first}',
  AssertionError() ||
  TypeError() ||
  RangeError() ||
  StateError() => '${error.runtimeType}: ${"$error".split("\n").first}',
  _ => '${error.runtimeType}',
};
