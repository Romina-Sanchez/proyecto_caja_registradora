import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../screens/auth/login_screen.dart';
import '../screens/inicio/inicio_screen.dart';
import '../services/configuracion_service.dart';

class CajaRegistradoraApp extends StatelessWidget {
  const CajaRegistradoraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ConfiguracionService.tema,
      builder: (context, temaSeleccionado, child) {
        return ValueListenableBuilder<double>(
          valueListenable: ConfiguracionService.escalaTexto,
          builder: (context, escala, child) {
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

              darkTheme: ThemeData(
                useMaterial3: true,
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF4F46E5),
                  brightness: Brightness.dark,
                ),
                fontFamily: 'Roboto',
              ),

              themeMode: temaSeleccionado,

              builder: (context, child) {
                final mediaQuery = MediaQuery.of(context);

                return MediaQuery(
                  data: mediaQuery.copyWith(
                    textScaler: TextScaler.linear(escala),
                  ),
                  child: child ?? const SizedBox.shrink(),
                );
              },

              home: StreamBuilder<User?>(
                stream: FirebaseAuth.instance.authStateChanges(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Scaffold(
                      body: Center(child: CircularProgressIndicator()),
                    );
                  }

                  if (snapshot.hasData) {
                    return const InicioScreen();
                  }

                  return const LoginScreen();
                },
              ),
            );
          },
        );
      },
    );
  }
}
