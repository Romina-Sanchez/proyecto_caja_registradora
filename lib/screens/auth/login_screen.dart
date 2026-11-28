import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../utils/validadores.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _confirmacionKey = GlobalKey<FormFieldState<String>>();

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

  Future<void> _recuperarContrasena() async {
    final controller = TextEditingController(text: _correo.text.trim());
    final formKey = GlobalKey<FormState>();
    var enviando = false;
    String? error;

    final enviado = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, actualizarDialogo) => AlertDialog(
          title: const Text('Restablecer contraseña'),
          content: Form(
            key: formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Escribe el correo de tu cuenta para recibir el enlace.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: controller,
                  autofocus: true,
                  maxLength: 254,
                  buildCounter: (
                    context, {
                    required currentLength,
                    required isFocused,
                    maxLength,
                  }) => null,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Correo electrónico',
                    prefixIcon: Icon(Icons.email_outlined),
                    border: OutlineInputBorder(),
                  ),
                  validator: Validadores.correo,
                  onChanged: (_) => actualizarDialogo(() => error = null),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: enviando ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: enviando || Validadores.correo(controller.text) != null
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      actualizarDialogo(() => enviando = true);
                      try {
                        await AuthService.enviarCorreoRestablecimiento(
                          correo: controller.text,
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (e) {
                        if (dialogContext.mounted) {
                          actualizarDialogo(
                            () => error = e.toString().replaceFirst(
                              'Exception: ',
                              '',
                            ),
                          );
                        }
                      } finally {
                        if (dialogContext.mounted) {
                          actualizarDialogo(() => enviando = false);
                        }
                      }
                    },
              child: enviando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Enviar enlace'),
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(milliseconds: 300), controller.dispose);
    if (enviado == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Solicitud enviada. Revisa tu correo electrónico.'),
        ),
      );
    }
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
                autovalidateMode: AutovalidateMode.onUserInteraction,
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
                      maxLength: 254,
                      buildCounter: (
                        context, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => null,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Correo electrónico',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: Validadores.correo,
                    ),

                    const SizedBox(height: 16),

                    TextFormField(
                      controller: _contrasena,
                      maxLength: 64,
                      buildCounter: (
                        context, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => null,
                      onChanged: (_) {
                        if (_esRegistro && _confirmacion.text.isNotEmpty) {
                          _confirmacionKey.currentState?.validate();
                        }
                      },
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
                      validator: Validadores.contrasena,
                    ),

                    if (_esRegistro) ...[
                      const SizedBox(height: 16),

                      TextFormField(
                        controller: _confirmacion,
                        key: _confirmacionKey,
                        maxLength: 64,
                        buildCounter: (
                          context, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Confirmar contraseña',
                          prefixIcon: Icon(Icons.lock_outline),
                          border: OutlineInputBorder(),
                        ),
                        validator: (valor) =>
                            Validadores.confirmacion(valor, _contrasena.text),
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

                    if (!_esRegistro)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _cargando ? null : _recuperarContrasena,
                          child: const Text('¿Olvidaste tu contraseña?'),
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
