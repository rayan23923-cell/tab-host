import 'dart:io';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:path/path.dart' as p;

class PdfViewerWidget extends StatelessWidget {
  final String path;
  final String? title;

  const PdfViewerWidget({
    super.key,
    required this.path,
    this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title ?? p.basename(path)),
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
      ),
      body: PdfPreview(
        build: (format) => File(path).readAsBytes(),
        allowPrinting: true,
        allowSharing: true,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        initialPageFormat: null,
      ),
    );
  }
}
