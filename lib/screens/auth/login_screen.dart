import 'package:flutter/material.dart';

import '../../services/auth_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();

  final _correo = TextEditingController();
  final _contrasena = TextEditingController();
  final _confirmacion = TextEditingController();

  bool _esRegistro = false;
  bool _mostrarContrasena = false;
  bool _cargando = false;

  @override
  void dispose() {
    _correo.dispose();
    _contrasena.dispose();
    _confirmacion.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();

    setState(() => _cargando = true);

    try {
      if (_esRegistro) {
        await AuthService.registrar(
          correo: _correo.text.trim(),
          contrasena: _contrasena.text,
        );
      } else {
        await AuthService.iniciarSesion(
          correo: _correo.text.trim(),
          contrasena: _contrasena.text,
        );
      }

      // Firebase actualizará automáticamente el estado de sesión.
    } catch (e) {
      if (!mounted) return;

      final mensaje = e.toString().replaceFirst('Exception: ', '');

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mensaje)));
    } finally {
      if (mounted) {
        setState(() => _cargando = false);
      }
    }
  }

  void _cambiarModo() {
    setState(() {
      _esRegistro = !_esRegistro;
      _contrasena.clear();
      _confirmacion.clear();
    });
  }

  String? _validarCorreo(String? valor) {
    if (valor == null || valor.trim().isEmpty) {
      return 'Ingresa tu correo electrónico.';
    }

    final correo = valor.trim();

    // Evitar espacios internos.
    if (correo.contains(RegExp(r'\s'))) {
      return 'El correo no debe contener espacios.';
    }

    // Debe existir una sola arroba.
    if ('@'.allMatches(correo).length != 1) {
      return 'El correo debe contener una sola arroba.';
    }

    // Validación de estructura y dominio.
    final expresion = RegExp(
      r'^[a-zA-Z0-9.!#$%&\x27*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?)+$',
    );

    if (!expresion.hasMatch(correo)) {
      return 'Ingresa un correo válido, por ejemplo usuario@gmail.com.';
    }

    if (correo.contains('..') ||
        correo.startsWith('.') ||
        correo.split('@').first.endsWith('.')) {
      return 'El formato del correo no es válido.';
    }

    return null;
  }

  String? _validarContrasena(String? valor) {
    if (valor == null || valor.isEmpty) {
      return 'Ingresa tu contraseña.';
    }

    if (valor.trim().isEmpty) {
      return 'La contraseña no puede contener solo espacios.';
    }

    if (valor.length < 6) {
      return 'Debe tener al menos 6 caracteres.';
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.point_of_sale_rounded,
                      size: 76,
                      color: tema.colorScheme.primary,
                    ),

                    const SizedBox(height: 16),

                    Text(
                      'Caja Inteligente',
                      textAlign: TextAlign.center,
                      style: tema.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 8),

                    Text(
                      _esRegistro
                          ? 'Crea tu cuenta para comenzar.'
                          : 'Inicia sesión para acceder a tu caja.',
                      textAlign: TextAlign.center,
                      style: tema.textTheme.bodyLarge,
                    ),

                    const SizedBox(height: 32),

                    TextFormField(
                      controller: _correo,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Correo electrónico',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: _validarCorreo,
                    ),

                    const SizedBox(height: 16),

                    TextFormField(
                      controller: _contrasena,
                      obscureText: !_mostrarContrasena,
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() {
                              _mostrarContrasena = !_mostrarContrasena;
                            });
                          },
                          icon: Icon(
                            _mostrarContrasena
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                        ),
                      ),
                      validator: _validarContrasena,
                    ),

                    if (_esRegistro) ...[
                      const SizedBox(height: 16),

                      TextFormField(
                        controller: _confirmacion,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Confirmar contraseña',
                          prefixIcon: Icon(Icons.lock_outline),
                          border: OutlineInputBorder(),
                        ),
                        validator: (valor) {
                          if (valor == null || valor.isEmpty) {
                            return 'Confirma tu contraseña.';
                          }

                          if (valor.trim().isEmpty) {
                            return 'La confirmación no puede contener solo espacios.';
                          }

                          if (valor != _contrasena.text) {
                            return 'Las contraseñas no coinciden.';
                          }

                          return null;
                        },
                      ),
                    ],

                    const SizedBox(height: 24),

                    SizedBox(
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: _cargando ? null : _enviar,
                        icon: _cargando
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                _esRegistro
                                    ? Icons.person_add_alt_1
                                    : Icons.login,
                              ),
                        label: Text(
                          _cargando
                              ? 'Procesando...'
                              : _esRegistro
                              ? 'Crear cuenta'
                              : 'Iniciar sesión',
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    TextButton(
                      onPressed: _cargando ? null : _cambiarModo,
                      child: Text(
                        _esRegistro
                            ? '¿Ya tienes cuenta? Inicia sesión'
                            : '¿No tienes cuenta? Regístrate',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
