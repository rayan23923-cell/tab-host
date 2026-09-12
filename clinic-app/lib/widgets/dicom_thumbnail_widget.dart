import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:dicom_parser/dicom_parser.dart';
import 'package:azo_clinic/utils/image_utils.dart';

class DicomThumbnailWidget extends StatefulWidget {
  final String path;
  final double? width;
  final double? height;

  const DicomThumbnailWidget({
    super.key,
    required this.path,
    this.width,
    this.height,
  });

  @override
  State<DicomThumbnailWidget> createState() => _DicomThumbnailWidgetState();
}

class _DicomThumbnailWidgetState extends State<DicomThumbnailWidget> {
  Uint8List? _imageBytes;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadThumbnail();
  }

  Future<void> _loadThumbnail() async {
    try {
      final bytes = await ImageUtils.getDicomThumbnail(widget.path);
      
      if (mounted) {
        if (bytes != null) {
          setState(() {
            _imageBytes = bytes;
            _isLoading = false;
          });
        } else {
          setState(() {
            _error = 'Failed to load thumbnail';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading DICOM thumbnail: $e');
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        width: widget.width,
        height: widget.height,
        color: Colors.grey[800],
        child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (_error != null || _imageBytes == null) {
      return Container(
        width: widget.width,
        height: widget.height,
        color: Colors.grey[800],
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.broken_image, color: Colors.white54, size: 32),
              SizedBox(height: 4),
              Text('DICOM', style: TextStyle(color: Colors.white54, fontSize: 10)),
            ],
          ),
        ),
      );
    }

    return Image.memory(
      _imageBytes!,
      width: widget.width,
      height: widget.height,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => Container(
        color: Colors.grey[800],
        child: const Center(child: Icon(Icons.error, color: Colors.red)),
      ),
    );
  }
}
