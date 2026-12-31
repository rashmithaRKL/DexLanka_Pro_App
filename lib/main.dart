import 'package:flutter/material.dart';

import 'app.dart';
import 'erp/features/session/connected_app.dart';

void main() {
  const preview = bool.fromEnvironment('ATLAS_PREVIEW');
  runApp(preview ? const AtlasApp() : const ConnectedApp());
}
