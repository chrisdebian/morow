import 'package:flutter/material.dart';
import 'package:morow/map/map_screen.dart';

void main() {
  runApp(const MorowApp());
}

class MorowApp extends StatelessWidget {
  const MorowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MOROW',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3D6B52),
        ),
      ),
      home: const MapScreen(),
    );
  }
}
