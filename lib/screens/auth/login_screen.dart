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
    final enviado = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _DialogoRestablecerContrasena(correoInicial: _correo.text.trim()),
    );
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

class _DialogoRestablecerContrasena extends StatefulWidget {
  const _DialogoRestablecerContrasena({required this.correoInicial});

  final String correoInicial;

  @override
  State<_DialogoRestablecerContrasena> createState() =>
      _DialogoRestablecerContrasenaState();
}

class _DialogoRestablecerContrasenaState
    extends State<_DialogoRestablecerContrasena> {
  late final TextEditingController _correo = TextEditingController(
    text: widget.correoInicial,
  );
  final _formKey = GlobalKey<FormState>();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    // El State del diálogo posee este controller y sus TextFormField hijos.
    // Flutter desmonta primero los campos y luego llama a este dispose.
    _correo.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (_enviando || !_formKey.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await AuthService.enviarCorreoRestablecimiento(correo: _correo.text);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
          _enviando = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Restablecer contraseña'),
    content: Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Escribe el correo de tu cuenta para recibir el enlace.'),
          const SizedBox(height: 16),
          TextFormField(
            controller: _correo,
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
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _enviando ? null : () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: _enviando || Validadores.correo(_correo.text) != null
            ? null
            : _enviar,
        child: _enviando
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Enviar enlace'),
      ),
    ],
  );
}
