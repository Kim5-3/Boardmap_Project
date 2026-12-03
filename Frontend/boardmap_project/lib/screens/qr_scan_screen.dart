import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../design/tokens.dart';
import '../services/connection/api_endpoint.dart';

/// Scans a BoardMap connection QR code and returns the server address (or null).
///
/// The backend shows these codes in its terminal (start_lan.ps1) and at /connect.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  static Future<String?> scan(BuildContext context) =>
      Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const QrScanScreen()));

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  String? _error;
  bool _done = false;

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      try {
        final url = parseConnectionQr(raw);
        _done = true;
        Navigator.of(context).pop(url);
        return;
      } on FormatException catch (error) {
        setState(() => _error = error.message);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Scan server QR code'),
        actions: [
          IconButton(
            tooltip: 'Toggle flashlight',
            onPressed: () => _controller.toggleTorch(),
            icon: const Icon(Icons.flashlight_on_outlined),
          ),
        ],
      ),
      body: Stack(fit: StackFit.expand, children: [
        MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => _CameraError(error: error),
        ),
        Center(
          child: Container(
            width: 240,
            height: 240,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 3),
              borderRadius: BorderRadius.circular(BmRadius.lg),
            ),
          ),
        ),
        Positioned(
          left: BmSpace.lg,
          right: BmSpace.lg,
          bottom: BmSpace.xl,
          child: Container(
            padding: const EdgeInsets.all(BmSpace.md),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: .7), borderRadius: BmRadius.control),
            child: Text(
              _error ?? 'Point the camera at the QR code shown on the laptop running the BoardMap server '
                  '(in the start_lan.ps1 window, or at http://localhost:8000/connect).',
              textAlign: TextAlign.center,
              style: TextStyle(color: _error == null ? Colors.white : const Color(0xFFFFB4AB), height: 1.4),
            ),
          ),
        ),
      ]),
    );
  }
}

class _CameraError extends StatelessWidget {
  const _CameraError({required this.error});
  final MobileScannerException error;

  @override
  Widget build(BuildContext context) {
    final message = error.errorCode == MobileScannerErrorCode.permissionDenied
        ? 'Camera permission was denied. Allow camera access for BoardMap in your phone settings, '
            'or enter the server address manually.'
        : 'The camera could not be started (${error.errorCode.name}). Enter the server address manually instead.';
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(BmSpace.xl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.no_photography_outlined, color: Colors.white, size: 48),
            const SizedBox(height: BmSpace.md),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, height: 1.4)),
            const SizedBox(height: BmSpace.md),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
              child: const Text('Enter address manually'),
            ),
          ]),
        ),
      ),
    );
  }
}
