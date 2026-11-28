import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';

class CodigoBarrasService {
  CodigoBarrasService({BarcodeScanner? scanner})
    : _scanner = scanner ?? BarcodeScanner(formats: [BarcodeFormat.all]);

  final BarcodeScanner _scanner;

  static String? validarCodigo(String? valor) {
    final codigo = valor?.trim();
    if (codigo == null || !RegExp(r'^\d+$').hasMatch(codigo)) return null;
    if (!const {8, 12, 13, 14}.contains(codigo.length)) return null;
    return codigo;
  }

  Future<List<String>> detectar(InputImage imagen) async {
    final codigos = await _scanner.processImage(imagen);
    return codigos
        .map((codigo) => codigo.rawValue?.trim() ?? '')
        .toList(growable: false);
  }

  static InputImage? convertirImagen(
    CameraImage image,
    CameraDescription camera,
    DeviceOrientation orientation,
  ) {
    final sensorOrientation = camera.sensorOrientation;
    const orientaciones = {
      DeviceOrientation.portraitUp: 0,
      DeviceOrientation.landscapeLeft: 90,
      DeviceOrientation.portraitDown: 180,
      DeviceOrientation.landscapeRight: 270,
    };
    final compensacion = orientaciones[orientation];
    if (compensacion == null) return null;

    final grados = camera.lensDirection == CameraLensDirection.front
        ? (sensorOrientation + compensacion) % 360
        : (sensorOrientation - compensacion + 360) % 360;
    final rotation = InputImageRotationValue.fromRawValue(grados);
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (rotation == null || format == null || image.planes.isEmpty) return null;

    Uint8List bytes;
    var formatFinal = format;
    if (Platform.isAndroid &&
        (format == InputImageFormat.yuv_420_888 ||
            format == InputImageFormat.yv12) &&
        image.planes.length == 3) {
      bytes = _convertirYuv420ANv21(image);
      formatFinal = InputImageFormat.nv21;
    } else if ((Platform.isAndroid && format == InputImageFormat.nv21) ||
        (Platform.isIOS && format == InputImageFormat.bgra8888)) {
      if (image.planes.length != 1) return null;
      bytes = image.planes.first.bytes;
    } else {
      return null;
    }

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: formatFinal,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  static Uint8List _convertirYuv420ANv21(CameraImage image) {
    final ancho = image.width;
    final alto = image.height;
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final bytes = Uint8List(ancho * alto + (ancho * alto ~/ 2));

    var destino = 0;
    for (var fila = 0; fila < alto; fila++) {
      final inicio = fila * yPlane.bytesPerRow;
      for (var columna = 0; columna < ancho; columna++) {
        final indice = inicio + columna * (yPlane.bytesPerPixel ?? 1);
        bytes[destino++] = yPlane.bytes[indice];
      }
    }

    final filasCroma = alto ~/ 2;
    final columnasCroma = ancho ~/ 2;
    for (var fila = 0; fila < filasCroma; fila++) {
      for (var columna = 0; columna < columnasCroma; columna++) {
        final indiceV =
            fila * vPlane.bytesPerRow + columna * (vPlane.bytesPerPixel ?? 1);
        final indiceU =
            fila * uPlane.bytesPerRow + columna * (uPlane.bytesPerPixel ?? 1);
        bytes[destino++] = vPlane.bytes[indiceV];
        bytes[destino++] = uPlane.bytes[indiceU];
      }
    }
    return bytes;
  }

  Future<void> dispose() => _scanner.close();
}
