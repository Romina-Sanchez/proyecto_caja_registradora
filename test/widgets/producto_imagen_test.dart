import 'package:caja_registradora/models/producto.dart';
import 'package:caja_registradora/widgets/producto_imagen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const producto = Producto(
    id: 'PROD001',
    nombre: 'Agua sin gas',
    precioCentimos: 200,
    categoria: 'Bebidas',
  );

  testWidgets('muestra el icono por categoría si no hay imagen', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const Scaffold(
          body: ProductoImagen(producto: producto, width: 80, height: 80),
        ),
      ),
    );

    expect(find.byIcon(Icons.local_drink_outlined), findsOneWidget);
  });

  testWidgets('un recurso local ausente usa el respaldo', (tester) async {
    const productoConImagen = Producto(
      id: 'PROD002',
      nombre: 'Agua con gas',
      precioCentimos: 250,
      categoria: 'Bebidas',
      imagenPath: 'assets/images/products/imagen_ausente.webp',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProductoImagen(
            producto: productoConImagen,
            width: 80,
            height: 80,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.local_drink_outlined), findsOneWidget);
  });

  testWidgets('carga una fotografía local verificada', (tester) async {
    const productoConImagen = Producto(
      id: 'PROD035',
      nombre: 'Chocolate con leche',
      marca: 'Sublime',
      presentacion: 'barra',
      precioCentimos: 450,
      categoria: 'Snacks y galletas',
      imagenPath: 'assets/images/products/PROD035_sublime_chocolate.jpg',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProductoImagen(
            producto: productoConImagen,
            width: 80,
            height: 80,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.cookie_outlined), findsNothing);
  });
}
