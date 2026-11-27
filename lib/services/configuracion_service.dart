import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ConfiguracionService {
  static late SharedPreferences _preferencias;

  static final ValueNotifier<ThemeMode> tema = ValueNotifier(ThemeMode.system);

  static final ValueNotifier<double> escalaTexto = ValueNotifier(1.0);

  static final ValueNotifier<Map<String, bool>> metodosPago =
      ValueNotifier(const {
        'efectivo': true,
        'tarjeta': true,
        'billetera_digital': false,
      });

  static Future<void> inicializar() async {
    _preferencias = await SharedPreferences.getInstance();

    final temaGuardado = _preferencias.getString('tema') ?? 'system';

    tema.value = switch (temaGuardado) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    escalaTexto.value = _preferencias.getDouble('escala_texto') ?? 1.0;

    metodosPago.value = {
      'efectivo': _preferencias.getBool('pago_efectivo') ?? true,
      'tarjeta': _preferencias.getBool('pago_tarjeta') ?? true,
      'billetera_digital':
          _preferencias.getBool('pago_billetera_digital') ?? false,
    };
  }

  static Future<void> cambiarTema(ThemeMode nuevoTema) async {
    tema.value = nuevoTema;

    final valor = switch (nuevoTema) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      _ => 'system',
    };

    await _preferencias.setString('tema', valor);
  }

  static Future<void> cambiarEscalaTexto(double escala) async {
    escalaTexto.value = escala;
    await _preferencias.setDouble('escala_texto', escala);
  }

  static Future<void> cambiarMetodoPago(String metodo, bool activo) async {
    const claves = {
      'efectivo': 'pago_efectivo',
      'tarjeta': 'pago_tarjeta',
      'billetera_digital': 'pago_billetera_digital',
    };
    final clave = claves[metodo];
    if (clave == null) return;

    metodosPago.value = {...metodosPago.value, metodo: activo};
    await _preferencias.setBool(clave, activo);
  }
}
