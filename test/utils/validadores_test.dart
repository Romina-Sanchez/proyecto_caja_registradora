import 'package:caja_registradora/utils/validadores.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Validadores.correo', () {
    test('rechaza correo vacío, incompleto, con espacios o varias arrobas', () {
      expect(Validadores.correo(''), isNotNull);
      expect(Validadores.correo('persona@@gmail.com'), isNotNull);
      expect(Validadores.correo('persona@gmail'), isNotNull);
      expect(Validadores.correo('persona @gmail.com'), isNotNull);
    });

    test('acepta una dirección con dominio estructurado', () {
      expect(Validadores.correo('persona@gmail.com'), isNull);
    });
  });

  group('Validadores.contrasena', () {
    test('exige entre 8 y 64 caracteres y contenido no vacío', () {
      expect(Validadores.contrasena(''), isNotNull);
      expect(Validadores.contrasena('1234567'), isNotNull);
      expect(Validadores.contrasena('        '), isNotNull);
      expect(Validadores.contrasena('12345678'), isNull);
      expect(Validadores.contrasena('a' * 65), isNotNull);
    });
  });

  group('Validadores.confirmacion', () {
    test('exige coincidencia exacta', () {
      expect(Validadores.confirmacion('diferente', 'correcta'), isNotNull);
      expect(Validadores.confirmacion('correcta', 'correcta'), isNull);
    });
  });

  group('Validadores.precio', () {
    test('acepta punto y coma decimal y convierte a centimos exactos', () {
      expect(Validadores.precio('3.50'), isNull);
      expect(Validadores.precio('3,50'), isNull);
      expect(Validadores.precioCentimos('3,50'), 350);
      expect(Validadores.precio('3.'), 'Ingresa un precio válido');
    });

    test(
      'rechaza importes vacíos, negativos, cero, inválidos o fuera de rango',
      () {
        expect(Validadores.precio(''), 'Ingresa el precio');
        expect(Validadores.precio('-5'), 'El precio debe ser mayor que cero');
        expect(Validadores.precio('0'), 'El precio debe ser mayor que cero');
        expect(Validadores.precio('3/5'), 'Ingresa un precio válido');
        expect(Validadores.precio('3.999'), 'Solo se permiten dos decimales');
        expect(Validadores.precio('abc'), 'El precio solo admite números');
        expect(Validadores.precio('1,2.3'), 'Ingresa un precio válido');
        expect(
          Validadores.precio('999999999999999999.99'),
          'El precio supera el máximo permitido (S/ 999,999.99)',
        );
      },
    );
  });
}
