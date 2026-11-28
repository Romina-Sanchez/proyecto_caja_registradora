import 'dart:async';
import 'dart:ui' show Offset;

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
      ResolutionPreset.veryHigh,
      enableAudio: false,
    );
    try {
      await controlador.initialize();
      await _configurarEnfoqueYExposicion(controlador);
      return controlador;
    } catch (_) {
      await controlador.dispose();
      rethrow;
    }
  }

  static Future<void> _configurarEnfoqueYExposicion(
    CameraController controlador,
  ) async {
    try {
      await controlador.setFocusMode(FocusMode.auto);
    } on CameraException {
      // Algunos dispositivos no permiten cambiar este modo desde la app.
    }

    try {
      await controlador.setExposureMode(ExposureMode.auto);
    } on CameraException {
      // Conserva la exposición predeterminada si el hardware no lo admite.
    }

    if (controlador.value.focusPointSupported) {
      try {
        await controlador.setFocusPoint(const Offset(0.5, 0.5));
      } on CameraException {
        // La cámara puede anunciar el punto y rechazarlo al aplicarlo.
      }
    }

    if (controlador.value.exposurePointSupported) {
      try {
        await controlador.setExposurePoint(const Offset(0.5, 0.5));
      } on CameraException {
        // La exposición automática general sigue activa como alternativa.
      }
    }
  }

  /// Vuelve a medir el centro del visor justo antes de tomar la foto.
  static Future<void> prepararCaptura(CameraController controlador) async {
    if (controlador.value.focusPointSupported) {
      try {
        await controlador.setFocusPoint(const Offset(0.5, 0.5));
      } on CameraException {
        // La captura puede continuar con el enfoque automático del dispositivo.
      }
    }
    if (controlador.value.exposurePointSupported) {
      try {
        await controlador.setExposurePoint(const Offset(0.5, 0.5));
      } on CameraException {
        // La cámara conserva su exposición automática predeterminada.
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 350));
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
