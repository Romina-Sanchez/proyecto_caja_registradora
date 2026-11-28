import 'package:caja_registradora/screens/auth/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('recuperación puede abrirse y cerrarse sin dejar el campo vivo', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

    for (var intento = 0; intento < 2; intento++) {
      await tester.tap(find.text('¿Olvidaste tu contraseña?'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(3));

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(2));
    }
  });
}
