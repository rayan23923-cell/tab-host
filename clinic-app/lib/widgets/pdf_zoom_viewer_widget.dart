import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:path/path.dart' as p;

class PdfZoomViewerWidget extends StatefulWidget {
  final String path;
  final String? title;

  const PdfZoomViewerWidget({
    super.key,
    required this.path,
    this.title,
  });

  @override
  State<PdfZoomViewerWidget> createState() => _PdfZoomViewerWidgetState();
}

class _PdfZoomViewerWidgetState extends State<PdfZoomViewerWidget> {
  final List<Uint8List> _pages = [];
  bool _isLoading = true;
  String? _error;
  int _rotation = 0; // 0, 1, 2, 3 corresponding to 0, 90, 180, 270 degrees
  final PageController _pageController = PageController();
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _renderPdf();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _renderPdf() async {
    try {
      final file = File(widget.path);
      if (!await file.exists()) {
        throw Exception("File not found");
      }
      
      final pdfBytes = await file.readAsBytes();
      
      // Rasterize all pages at 150 DPI for good quality/performance balance
      await for (final page in Printing.raster(pdfBytes, dpi: 150)) {
        final imageBytes = await page.toPng();
        if (mounted) {
          setState(() {
            _pages.add(imageBytes);
          });
        }
      }
      
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  void _rotate() {
    setState(() {
      _rotation = (_rotation + 1) % 4;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title ?? p.basename(widget.path), style: const TextStyle(fontSize: 16)),
            if (!_isLoading && _pages.isNotEmpty)
              Text(
                'Page ${_currentPage + 1} of ${_pages.length}',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
          ],
        ),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.rotate_right),
            tooltip: 'Rotate',
            onPressed: _rotate,
          ),
          IconButton(
            icon: const Icon(Icons.print),
            onPressed: () => Printing.layoutPdf(onLayout: (_) => File(widget.path).readAsBytesSync()),
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => Printing.sharePdf(bytes: File(widget.path).readAsBytesSync(), filename: p.basename(widget.path)),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error, color: Colors.red, size: 48),
            const SizedBox(height: 16),
            Text(_error!, style: const TextStyle(color: Colors.white)),
          ],
        ),
      );
    }

    if (_isLoading && _pages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return PageView.builder(
      controller: _pageController,
      physics: const BouncingScrollPhysics(), // Allow scrolling always, InteractiveViewer handles the rest usually
      itemCount: _pages.length,
      onPageChanged: (index) {
        setState(() {
          _currentPage = index;
        });
      },
      itemBuilder: (context, index) {
        return _ZoomablePage(
          imageBytes: _pages[index], 
          rotation: _rotation
        );
      },
    );
  }
}

class _ZoomablePage extends StatefulWidget {
  final Uint8List imageBytes;
  final int rotation;

  const _ZoomablePage({required this.imageBytes, required this.rotation});

  @override
  State<_ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<_ZoomablePage> with AutomaticKeepAliveClientMixin {
  final TransformationController _controller = TransformationController();

  @override
  bool get wantKeepAlive => true; // Keep state when paging

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        return InteractiveViewer(
          transformationController: _controller,
          minScale: 1.0,
          maxScale: 4.0,
          panEnabled: true,
          scaleEnabled: true,
          onInteractionEnd: (details) {
             // Optional: Snap back if needed, currently default behavior is fine.
          },
          child: Container(
            width: constraints.maxWidth,
            height: constraints.maxHeight,
            alignment: Alignment.center,
            child: RotatedBox(
              quarterTurns: widget.rotation,
              child: Image.memory(
                widget.imageBytes,
                fit: BoxFit.contain,
              ),
            ),
          ),
        );
      },
    );
  }
}
