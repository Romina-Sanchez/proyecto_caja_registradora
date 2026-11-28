import 'package:caja_registradora/services/codigo_barras_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CodigoBarrasService.validarCodigo', () {
    test('acepta formatos comerciales numéricos', () {
      expect(CodigoBarrasService.validarCodigo('12345670'), '12345670');
      expect(CodigoBarrasService.validarCodigo('123456789012'), '123456789012');
      expect(
        CodigoBarrasService.validarCodigo('1234567890123'),
        '1234567890123',
      );
      expect(
        CodigoBarrasService.validarCodigo('12345678901234'),
        '12345678901234',
      );
    });

    test('rechaza valores vacíos, alfanuméricos o de longitud inválida', () {
      expect(CodigoBarrasService.validarCodigo(null), isNull);
      expect(CodigoBarrasService.validarCodigo(''), isNull);
      expect(CodigoBarrasService.validarCodigo('ABC12345'), isNull);
      expect(CodigoBarrasService.validarCodigo('1234567'), isNull);
      expect(CodigoBarrasService.validarCodigo('12345678901'), isNull);
    });
  });
}
