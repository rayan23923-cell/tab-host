import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/theme_provider.dart';
import 'sumerian_loading_widget.dart';

class ThemedLoadingIndicator extends StatelessWidget {
  final double size;
  final Color? color;

  const ThemedLoadingIndicator({super.key, this.size = 30.0, this.color});

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    
    if (themeProvider.themeMode == AppThemeMode.sumerian) {
      return SumerianLoadingWidget(size: size, color: color);
    }
    
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: 3,
        color: color,
      ),
    );
  }
}
