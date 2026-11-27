import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ConfiguracionService {
  static late SharedPreferences _preferencias;

  static final ValueNotifier<ThemeMode> tema = ValueNotifier(ThemeMode.system);

  static final ValueNotifier<double> escalaTexto = ValueNotifier(1.0);

  static Future<void> inicializar() async {
    _preferencias = await SharedPreferences.getInstance();

    final temaGuardado = _preferencias.getString('tema') ?? 'system';

    tema.value = switch (temaGuardado) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    escalaTexto.value = _preferencias.getDouble('escala_texto') ?? 1.0;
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
}
