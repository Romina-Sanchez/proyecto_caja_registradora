import 'package:camera/camera.dart';

/// Helpers para preparar la cámara trasera usada por el escáner.
class CameraService {
  static Future<CameraController> crearControlador() async {
    final camaras = await availableCameras();
    if (camaras.isEmpty) {
      throw CameraException('NoCamera', 'No se encontró una cámara.');
    }

    final trasera = camaras.where(
      (camara) => camara.lensDirection == CameraLensDirection.back,
    );
    final controlador = CameraController(
      trasera.isEmpty ? camaras.first : trasera.first,
      ResolutionPreset.medium,
      enableAudio: false,
    );
    try {
      await controlador.initialize();
      return controlador;
    } catch (_) {
      await controlador.dispose();
      rethrow;
    }
  }

  static String mensajeError(CameraException error) {
    return switch (error.code) {
      'CameraAccessDenied' => 'Permite el acceso a la cámara para continuar.',
      'CameraAccessDeniedWithoutPrompt' =>
        'Activa el permiso de cámara en los ajustes del dispositivo.',
      'CameraAccessRestricted' =>
        'El acceso a la cámara está restringido en este dispositivo.',
      'NoCamera' => 'Este dispositivo no tiene una cámara disponible.',
      _ => 'No se pudo iniciar la cámara. Revisa el dispositivo e inténtalo otra vez.',
    };
  }
}
