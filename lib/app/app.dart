import 'package:flutter/material.dart';
import '../screens/inicio/inicio_screen.dart';

class CajaRegistradoraApp extends StatelessWidget {
  const CajaRegistradoraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Caja inteligente',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4F46E5),
          brightness: Brightness.light,
        ),
        fontFamily: 'Roboto',
      ),
      home: const InicioScreen(),
    );
  }
}
