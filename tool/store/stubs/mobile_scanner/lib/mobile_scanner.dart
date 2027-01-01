import 'package:flutter/widgets.dart';

enum DetectionSpeed { noDuplicates }

enum BarcodeFormat { qrCode }

enum MobileScannerErrorCode { permissionDenied, unsupported }

class MobileScannerException implements Exception {
  const MobileScannerException({required this.errorCode});
  final MobileScannerErrorCode errorCode;
}

class Barcode {
  const Barcode({this.rawValue});
  final String? rawValue;
}

class BarcodeCapture {
  const BarcodeCapture({this.barcodes = const []});
  final List<Barcode> barcodes;
}

class MobileScannerController {
  MobileScannerController({
    DetectionSpeed? detectionSpeed,
    List<BarcodeFormat> formats = const [],
  });
  Future<void> dispose() async {}
}

class MobileScanner extends StatelessWidget {
  const MobileScanner({
    super.key,
    this.controller,
    this.onDetect,
    this.errorBuilder,
  });
  final MobileScannerController? controller;
  final void Function(BarcodeCapture capture)? onDetect;
  final Widget Function(BuildContext, MobileScannerException)? errorBuilder;

  @override
  Widget build(BuildContext context) =>
      errorBuilder?.call(
        context,
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.unsupported,
        ),
      ) ??
      const SizedBox();
}
