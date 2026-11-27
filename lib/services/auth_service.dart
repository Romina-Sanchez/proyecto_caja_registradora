import 'package:firebase_auth/firebase_auth.dart';

class AuthService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;

  // Obtener el usuario actual.
  static User? get usuarioActual => _auth.currentUser;

  // Escuchar cambios en la sesión.
  static Stream<User?> get cambiosDeSesion => _auth.authStateChanges();

  // Crear una cuenta.
  static Future<void> registrar({
    required String correo,
    required String contrasena,
  }) async {
    try {
      await _auth.createUserWithEmailAndPassword(
        email: correo.trim(),
        password: contrasena,
      );
    } on FirebaseAuthException catch (e) {
      throw Exception(_mensajeError(e.code));
    }
  }

  // Iniciar sesión.
  static Future<void> iniciarSesion({
    required String correo,
    required String contrasena,
  }) async {
    try {
      await _auth.signInWithEmailAndPassword(
        email: correo.trim(),
        password: contrasena,
      );
    } on FirebaseAuthException catch (e) {
      throw Exception(_mensajeError(e.code));
    }
  }

  // Cerrar sesión.
  static Future<void> cerrarSesion() async {
    await _auth.signOut();
  }

  // Mensajes comprensibles para el usuario.
  static String _mensajeError(String codigo) {
    switch (codigo) {
      case 'invalid-email':
        return 'El correo electrónico no tiene un formato válido.';
      case 'user-not-found':
      case 'invalid-credential':
        return 'El correo o la contraseña son incorrectos.';
      case 'email-already-in-use':
        return 'Ya existe una cuenta registrada con ese correo.';
      case 'weak-password':
        return 'La contraseña debe tener al menos 6 caracteres.';
      case 'network-request-failed':
        return 'No hay conexión. Comprueba tu internet.';
      case 'too-many-requests':
        return 'Demasiados intentos. Inténtalo más tarde.';
      default:
        return 'No se pudo completar la operación. Inténtalo nuevamente.';
    }
  }
}
