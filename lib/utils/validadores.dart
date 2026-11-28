class Validadores {
  Validadores._();

  static String? correo(String? valor) {
    if (valor == null || valor.isEmpty) {
      return 'Ingresa tu correo electrónico.';
    }
    if (valor.length > 254) {
      return 'El correo no debe superar 254 caracteres.';
    }
    if (valor.contains(RegExp(r'\s'))) {
      return 'El correo no debe contener espacios.';
    }
    if ('@'.allMatches(valor).length != 1) {
      return 'El correo debe contener una sola arroba.';
    }
    final partes = valor.split('@');
    if (partes.first.isEmpty || partes.last.isEmpty) {
      return 'Ingresa un correo válido.';
    }
    final local = partes.first;
    final dominio = partes.last;
    if (local.length > 64 ||
        local.startsWith('.') ||
        local.endsWith('.') ||
        local.contains('..')) {
      return 'El formato del correo no es válido.';
    }
    final etiquetas = dominio.split('.');
    if (etiquetas.length < 2 ||
        etiquetas.any(
          (e) =>
              e.isEmpty ||
              e.length > 63 ||
              e.startsWith('-') ||
              e.endsWith('-'),
        ) ||
        etiquetas.last.length < 2 ||
        !RegExp(r'^[a-zA-Z]{2,63}$').hasMatch(etiquetas.last)) {
      return 'Ingresa un dominio válido, por ejemplo usuario@gmail.com.';
    }
    final regex = RegExp(r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+$");
    if (!regex.hasMatch(local) ||
        !RegExp(r'^[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$').hasMatch(dominio)) {
      return 'Ingresa un correo válido, por ejemplo usuario@gmail.com.';
    }
    return null;
  }

  static String? contrasena(String? valor) {
    if (valor == null || valor.isEmpty) {
      return 'Ingresa tu contraseña.';
    }
    if (valor.trim().isEmpty) {
      return 'La contraseña no puede contener solo espacios.';
    }
    if (valor.length < 8) {
      return 'Debe tener al menos 8 caracteres.';
    }
    if (valor.length > 64) {
      return 'No debe superar 64 caracteres.';
    }
    return null;
  }

  static String? confirmacion(String? valor, String contrasena) {
    if (valor == null || valor.isEmpty) {
      return 'Confirma tu contraseña.';
    }
    if (valor != contrasena) {
      return 'Las contraseñas no coinciden.';
    }
    return null;
  }

  static String? precio(String? valor) {
    if (valor == null || valor.trim().isEmpty) {
      return 'Ingresa el precio';
    }
    final texto = valor.trim();
    if (RegExp(r'[a-zA-Z]').hasMatch(texto)) {
      return 'El precio solo admite números';
    }
    if (texto.startsWith('-')) return 'El precio debe ser mayor que cero';
    if (RegExp(r'[/+:;]').hasMatch(texto)) return 'Ingresa un precio válido';
    if (RegExp(r'[.,]\d{3,}$').hasMatch(texto)) {
      return 'Solo se permiten dos decimales';
    }
    if (!RegExp(r'^\d+(?:[.,]\d{1,2})?$').hasMatch(texto)) {
      return 'Ingresa un precio válido';
    }
    final canonico = texto.replaceAll(',', '.');
    final partes = canonico.split('.');
    if (partes.length > 2) return 'Ingresa un precio válido';
    final parteEntera = partes.first.replaceFirst(RegExp(r'^0+'), '');
    if (parteEntera.length > 6 ||
        (parteEntera.length == 6 && parteEntera.compareTo('999999') > 0)) {
      return 'El precio supera el máximo permitido (S/ 999,999.99)';
    }
    final centimos = precioCentimos(texto);
    if (centimos <= 0) return 'El precio debe ser mayor que cero';
    if (centimos > 99999999) {
      return 'El precio supera el máximo permitido (S/ 999,999.99)';
    }
    return null;
  }

  static int precioCentimos(String valor) {
    final partes = valor.trim().replaceAll(',', '.').split('.');
    final enteros = int.tryParse(partes[0]) ?? 0;
    final decimales = partes.length == 1 ? '' : partes[1];
    return enteros * 100 + int.parse(('${decimales}00').substring(0, 2));
  }
}
