import 'package:flutter/material.dart';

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
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
      ),
      home: const Scaffold(
        body: Center(child: Text('MOROW — coming soon')),
      ),
    );
  }
}
