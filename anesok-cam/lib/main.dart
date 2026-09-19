import 'package:flutter/material.dart';

import 'ui/live_screen.dart';

void main() => runApp(const AnesokCamApp());

class AnesokCamApp extends StatelessWidget {
  const AnesokCamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ANESOK Cam',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const LiveScreen(),
    );
  }
}
