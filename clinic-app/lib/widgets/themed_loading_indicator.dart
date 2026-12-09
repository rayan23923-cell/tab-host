import 'package:flutter/material.dart';

/// The app's one loading spinner, in the current accent colour.
class ThemedLoadingIndicator extends StatelessWidget {
  final double size;
  final Color? color;

  const ThemedLoadingIndicator({super.key, this.size = 30.0, this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: 3,
        strokeCap: StrokeCap.round,
        color: color,
      ),
    );
  }
}
