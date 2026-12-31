import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/basics.dart';
import '../../core/language.dart';
import '../../core/api.dart';

class BarcodePage extends StatefulWidget {
  const BarcodePage(this.api, {super.key, this.serial = false});
  final bool serial;
  final ErpApi api;
  @override
  State<BarcodePage> createState() => _BarcodePageState();
}

class _BarcodePageState extends State<BarcodePage> {
  final field = TextEditingController();
  bool busy = false, camera = false;
  String? error;
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  Future<void> lookup(String code) async {
    if (busy || code.trim().isEmpty) return;
    if (widget.serial) {
      camera = false;
      Navigator.of(context).pop(<String, dynamic>{'serial': code.trim()});
      return;
    }
    setState(() {
      field.text = code;
      busy = true;
      camera = false;
      error = null;
    });
    try {
      final result = await widget.api.barcode(code);
      result.object('item');
      if (mounted) Navigator.of(context).pop(result);
    } on ErpError catch (e) {
      if (mounted) {
        setState(() {
          error = e.message;
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Words(widget.serial ? 'Scan serial' : 'Scan barcode'),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          DexCard(
            child: AspectRatio(
              aspectRatio: 1.45,
              child: camera
                  ? MobileScanner(
                      errorBuilder: (_, error) => const Center(
                        child: Words(
                          'Camera unavailable. Enter the code below.',
                        ),
                      ),
                      onDetect: (capture) {
                        final code = capture.barcodes.firstOrNull?.rawValue;
                        if (mounted && camera && code != null) lookup(code);
                      },
                    )
                  : Center(
                      child: FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => setState(() => camera = true),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Words('Open camera'),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: field,
            enabled: !busy,
            onSubmitted: lookup,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: tr('Barcode'),
              border: OutlineInputBorder(),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Txt(error!, color: context.colors.dangerInk),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : () => lookup(field.text),
            child: Words(
              busy
                  ? 'Looking up…'
                  : widget.serial
                  ? 'Add serial'
                  : 'Find product',
            ),
          ),
        ],
      ),
    ),
  );
}
