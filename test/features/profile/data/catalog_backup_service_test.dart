import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:petfood_catalogo/core/database/app_database.dart';
import 'package:petfood_catalogo/features/profile/data/catalog_backup_service.dart';
import 'package:archive/archive.dart';

/// Proveedor de rutas temporales para las pruebas.
/// Evita utilizar los directorios reales de la aplicación.
class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.root);

  final String root;

  @override
  Future<String?> getTemporaryPath() async {
    return p.join(root, 'temporary');
  }

  @override
  Future<String?> getApplicationSupportPath() async {
    return p.join(root, 'support');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final originalPathProvider = PathProviderPlatform.instance;

  late Directory testDirectory;
  late AppDatabase sourceDatabase;
  late AppDatabase targetDatabase;

  // ==========================================================
  // PREPARACIÓN DE LAS PRUEBAS
  // ==========================================================

  setUp(() async {
    testDirectory = await Directory.systemTemp.createTemp('petfood_zip_test_');

    await Directory(p.join(testDirectory.path, 'temporary'))
        .create(recursive: true);

    await Directory(p.join(testDirectory.path, 'support', 'product_images'))
        .create(recursive: true);

    PathProviderPlatform.instance = _TestPathProvider(testDirectory.path);

    // Dos bases SQLite completamente independientes.
    sourceDatabase = AppDatabase(NativeDatabase.memory());
    targetDatabase = AppDatabase(NativeDatabase.memory());
  });

  // ==========================================================
  // LIMPIEZA DESPUÉS DE CADA PRUEBA
  // ==========================================================

  tearDown(() async {
    await sourceDatabase.close();
    await targetDatabase.close();

    PathProviderPlatform.instance = originalPathProvider;

    if (await testDirectory.exists()) {
      await testDirectory.delete(recursive: true);
    }
  });

  // ==========================================================
  // PRUEBA 1: RESTAURACIÓN COMPLETA DESDE ZIP
  // ==========================================================

  test(
    'ZIP restaura un producto nuevo, nutrientes e imágenes locales',
    () async {
      // Imagen PNG de 1x1 píxel utilizada para las pruebas.
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1Pe'
        'AAAADElEQVR4nGP4//8/AAX+Av4N70a4AAAAAElFTkSuQmCC',
      );

      final imagesRoot = p.join(
        testDirectory.path,
        'support',
        'product_images',
      );

      final mainImage = File(p.join(imagesRoot, 'producto_origen.png'));

      final nutritionImage = File(p.join(imagesRoot, 'nutricion_origen.png'));

      await mainImage.writeAsBytes(pngBytes);
      await nutritionImage.writeAsBytes(pngBytes);

      // ------------------------------------------------------
      // 1. CREAR PRODUCTO EN BASE DE DATOS DE ORIGEN
      // ------------------------------------------------------

      final originalId = await sourceDatabase.createProduct(
        ProductsCompanion.insert(
          name: 'Producto ZIP de prueba',
          category: 'Perros',
          description: 'Alimento de prueba para validar restauración',
          price: 24990,
          presentation: const Value('2 kg'),
          productImagePath: Value(mainImage.path),
        ),
      );

      // ------------------------------------------------------
      // 2. AGREGAR VALORES NUTRICIONALES
      // ------------------------------------------------------

      await sourceDatabase
          .into(sourceDatabase.productNutritionValues)
          .insert(
            ProductNutritionValuesCompanion.insert(
              productId: originalId,
              nutrientName: 'Proteínas',
              amount: 26.5,
              unit: '%',
              referenceBasis: const Value('Por 100 g'),
              sortOrder: const Value(0),
            ),
          );

      await sourceDatabase
          .into(sourceDatabase.productNutritionValues)
          .insert(
            ProductNutritionValuesCompanion.insert(
              productId: originalId,
              nutrientName: 'Grasas',
              amount: 12,
              unit: '%',
              referenceBasis: const Value('Por 100 g'),
              sortOrder: const Value(1),
            ),
          );

      // ------------------------------------------------------
      // 3. AGREGAR FOTOGRAFÍAS NUTRICIONALES
      // ------------------------------------------------------

      await sourceDatabase
          .into(sourceDatabase.productNutritionImages)
          .insert(
            ProductNutritionImagesCompanion.insert(
              productId: originalId,
              imagePath: Value(nutritionImage.path),
              sortOrder: const Value(0),
            ),
          );

      await sourceDatabase
          .into(sourceDatabase.productNutritionImages)
          .insert(
            ProductNutritionImagesCompanion.insert(
              productId: originalId,
              imageUrl: const Value('https://example.com/nutricion.png'),
              sortOrder: const Value(1),
            ),
          );

      // ------------------------------------------------------
      // 4. CREAR PRODUCTO EXISTENTE EN DESTINO
      // ------------------------------------------------------

      // Ocupar el primer ID para comprobar que la importación
      // reasigna correctamente las claves foráneas.

      await targetDatabase.createProduct(
        ProductsCompanion.insert(
          name: 'Producto que ya existía',
          category: 'Gatos',
          description: 'No debe cambiar al importar',
          price: 9900,
        ),
      );

      // ------------------------------------------------------
      // 5. EXPORTAR ZIP DESDE ORIGEN
      // ------------------------------------------------------

      final zipFile = await CatalogBackupService(sourceDatabase)
          .exportArchive();

      final zipBytes = await zipFile.readAsBytes();

      expect(zipBytes, isNotEmpty);

      // ------------------------------------------------------
      // 6. IMPORTAR ZIP EN DESTINO
      // ------------------------------------------------------

      final importer = CatalogBackupService(targetDatabase);

      final result = await importer.importArchive(zipBytes);

      expect(result.added, 1);
      expect(result.skipped, 0);

      // ------------------------------------------------------
      // 7. VALIDAR PRODUCTO RESTAURADO
      // ------------------------------------------------------

      final products = await targetDatabase.getAllProducts();

      expect(products, hasLength(2));

      final restored = products.singleWhere(
        (product) => product.name == 'Producto ZIP de prueba',
      );

      expect(restored.id, isNot(originalId));
      expect(restored.category, 'Perros');

      expect(
        restored.description,
        'Alimento de prueba para validar restauración',
      );

      expect(restored.price, 24990);
      expect(restored.presentation, '2 kg');

      // Verificar fotografía principal restaurada.
      expect(restored.productImagePath, isNotNull);

      expect(await File(restored.productImagePath!).readAsBytes(), pngBytes);

      // ------------------------------------------------------
      // 8. VALIDAR VALORES NUTRICIONALES
      // ------------------------------------------------------

      final nutrients = await (targetDatabase.select(
        targetDatabase.productNutritionValues,
      )..where((row) => row.productId.equals(restored.id))).get();

      expect(nutrients, hasLength(2));

      expect(
        nutrients.map((n) => n.nutrientName),
        containsAll(['Proteínas', 'Grasas']),
      );

      expect(
        nutrients.singleWhere((n) => n.nutrientName == 'Proteínas').amount,
        26.5,
      );

      expect(nutrients.every((n) => n.productId == restored.id), isTrue);

      // ------------------------------------------------------
      // 9. VALIDAR FOTOGRAFÍAS NUTRICIONALES
      // ------------------------------------------------------

      final photos = await (targetDatabase.select(
        targetDatabase.productNutritionImages,
      )..where((row) => row.productId.equals(restored.id))).get();

      expect(photos, hasLength(2));

      // Fotografía local.
      final localPhoto = photos.singleWhere((photo) => photo.imagePath != null);

      expect(await File(localPhoto.imagePath!).readAsBytes(), pngBytes);

      // Fotografía mediante URL.
      expect(
        photos.singleWhere((photo) => photo.imageUrl != null).imageUrl,
        'https://example.com/nutricion.png',
      );

      // Validar claves foráneas.
      expect(photos.every((photo) => photo.productId == restored.id), isTrue);

      // ------------------------------------------------------
      // 10. COMPROBAR DETECCIÓN DE DUPLICADOS
      // ------------------------------------------------------

      final duplicateResult = await importer.importArchive(zipBytes);

      expect(duplicateResult.added, 0);
      expect(duplicateResult.skipped, 1);

      // Los productos no deben duplicarse.
      expect(await targetDatabase.getAllProducts(), hasLength(2));

      // Los nutrientes tampoco deben duplicarse.
      expect(
        await targetDatabase
            .select(targetDatabase.productNutritionValues)
            .get(),
        hasLength(2),
      );

      // Las fotografías tampoco deben duplicarse.
      expect(
        await targetDatabase
            .select(targetDatabase.productNutritionImages)
            .get(),
        hasLength(2),
      );
    },
  );

  // ==========================================================
  // PRUEBA 2: ZIP INVÁLIDO
  // ==========================================================

  test('Un ZIP inválido no modifica la base de datos de destino', () async {
    // ------------------------------------------------------
    // 1. CREAR PRODUCTO QUE DEBE CONSERVARSE
    // ------------------------------------------------------

    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto protegido',
        category: 'Perros',
        description: 'Debe permanecer después del error',
        price: 12990,
      ),
    );

    // ------------------------------------------------------
    // 2. INTENTAR IMPORTAR DATOS INVÁLIDOS
    // ------------------------------------------------------

    await expectLater(
      CatalogBackupService(targetDatabase).importArchive([1, 2, 3, 4]),
      throwsA(isA<Exception>()),
    );

    // ------------------------------------------------------
    // 3. COMPROBAR QUE NO SE MODIFICÓ SQLITE
    // ------------------------------------------------------

    final products = await targetDatabase.getAllProducts();

    expect(products, hasLength(1));

    expect(products.single.name, 'Producto protegido');
  });

  // ==========================================================
  // PRUEBA 3: EXPORTACIÓN E IMPORTACIÓN CSV
  // ==========================================================

  test('CSV importa productos nuevos y evita duplicados', () async {
    // Crear producto en la base de origen.
    await sourceDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Alimento CSV de prueba',
        category: 'Gatos',
        description: 'Alimento seco para gatos',
        price: 18990,
        presentation: const Value('3 kg'),
        productImageUrl: const Value('https://example.com/alimento.jpg'),
      ),
    );

    // Exportar CSV utilizando el servicio real.
    final exporter = CatalogBackupService(sourceDatabase);
    final csvFile = await exporter.exportProductsCsv();

    final csvBytes = await csvFile.readAsBytes();

    expect(csvBytes, isNotEmpty);

    // Importar en la base temporal de destino.
    final importer = CatalogBackupService(targetDatabase);

    final result = await importer.importProductsCsv(csvBytes);

    expect(result.added, 1);
    expect(result.skipped, 0);

    // Comprobar los datos restaurados.
    final products = await targetDatabase.getAllProducts();

    expect(products, hasLength(1));

    final product = products.single;

    expect(product.name, 'Alimento CSV de prueba');
    expect(product.category, 'Gatos');
    expect(product.description, 'Alimento seco para gatos');
    expect(product.price, 18990);
    expect(product.presentation, '3 kg');
    expect(product.productImageUrl, 'https://example.com/alimento.jpg');

    // Volver a importar el mismo CSV.
    final duplicateResult = await importer.importProductsCsv(csvBytes);

    expect(duplicateResult.added, 0);
    expect(duplicateResult.skipped, 1);

    // El catálogo debe mantener un solo producto.
    expect(await targetDatabase.getAllProducts(), hasLength(1));
  });

  // ==========================================================
  // PRUEBA 4: CSV CON ENCABEZADOS INCORRECTOS
  // ==========================================================

  test('CSV rechaza encabezados incorrectos sin modificar SQLite', () async {
    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto protegido',
        category: 'Perros',
        description: 'Debe conservarse',
        price: 12990,
      ),
    );

    // Este archivo no contiene las columnas esperadas.
    const invalidCsv =
        'nombre;categoria;precio_clp\n'
        'Producto inválido;Perros;9990\n';

    final importer = CatalogBackupService(targetDatabase);

    await expectLater(
      importer.importProductsCsv(utf8.encode(invalidCsv)),
      throwsA(isA<FormatException>()),
    );

    // Verificar que el producto original siga intacto.
    final products = await targetDatabase.getAllProducts();

    expect(products, hasLength(1));
    expect(products.single.name, 'Producto protegido');
    expect(products.single.price, 12990);
  });

  // ==========================================================
  // PRUEBA 5: CSV CON PRECIO INVÁLIDO
  // ==========================================================

  test('CSV rechaza precios inválidos sin importar parcialmente', () async {
    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto existente',
        category: 'Gatos',
        description: 'Debe permanecer intacto',
        price: 15990,
      ),
    );

    // Primera fila válida, segunda fila inválida.
    const invalidCsv =
        'nombre;categoria;descripcion;precio_clp;presentacion;foto_url\n'
        'Producto válido;Perros;Alimento seco;10990;2 kg;\n'
        'Producto incorrecto;Gatos;Alimento húmedo;precio-invalido;1 kg;\n';

    final importer = CatalogBackupService(targetDatabase);

    await expectLater(
      importer.importProductsCsv(utf8.encode(invalidCsv)),
      throwsA(isA<FormatException>()),
    );

    // Ninguno de los productos nuevos debe importarse.
    final products = await targetDatabase.getAllProducts();

    expect(products, hasLength(1));
    expect(products.single.name, 'Producto existente');
    expect(products.single.price, 15990);
  });

  test('ZIP rechaza encabezados internos incorrectos', () async {
    // Conservar un producto existente.
    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto protegido',
        category: 'Perros',
        description: 'No debe modificarse',
        price: 12990,
      ),
    );

    // ZIP con metadatos válidos, pero encabezado incorrecto.
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'metadata.json',
          '{"app":"petfood_catalogo",'
              '"format_version":1,"product_count":0}',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'productos.csv',
          'codigo;nombre;categoria;descripcion;precio_clp;'
              'presentacion;foto_principal;fecha_creacion;fecha_edicion\n',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'nutrientes.csv',
          'producto_id;nutriente;cantidad;unidad;'
              'referencia;calificador;orden\n',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'fotos_nutricionales.csv',
          'producto_id;imagen;orden\n',
        ),
      );

    final zipBytes = ZipEncoder().encodeBytes(archive);

    final importer = CatalogBackupService(targetDatabase);

    // Debe rechazar el encabezado "codigo" en vez de "id".
    await expectLater(
      importer.importArchive(zipBytes),
      throwsA(isA<FormatException>()),
    );

    final products = await targetDatabase.getAllProducts();

    expect(products, hasLength(1));
    expect(products.single.name, 'Producto protegido');
  });

  test('ZIP rechaza imágenes inexistentes sin modificar SQLite', () async {
    // Producto existente que debemos conservar.
    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto protegido',
        category: 'Perros',
        description: 'No debe modificarse',
        price: 12990,
      ),
    );

    // Respaldo con referencia a una imagen inexistente.
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'metadata.json',
          '{"app":"petfood_catalogo",'
              '"format_version":1,"product_count":1}',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'productos.csv',
          'id;nombre;categoria;descripcion;precio_clp;'
              'presentacion;foto_principal;fecha_creacion;fecha_edicion\n'
              '1;Producto importado;Gatos;Alimento seco;15990;'
              '2 kg;imagenes/principal_1.png;'
              '2026-11-29T12:00:00;2026-11-29T12:00:00\n',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'nutrientes.csv',
          'producto_id;nutriente;cantidad;unidad;'
              'referencia;calificador;orden\n',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'fotos_nutricionales.csv',
          'producto_id;imagen;orden\n',
        ),
      );

    // El archivo imagenes/principal_1.png
    // NO está incluido intencionalmente.

    final zipBytes = ZipEncoder().encodeBytes(archive);

    final importer = CatalogBackupService(targetDatabase);

    await expectLater(
      importer.importArchive(zipBytes),
      throwsA(isA<FormatException>()),
    );

    // Verificar que no se importó ningún producto.
    final products = await targetDatabase.getAllProducts();

    expect(products, hasLength(1));
    expect(products.single.name, 'Producto protegido');
    expect(products.single.price, 12990);

    // Tampoco deben aparecer nutrientes ni fotografías.
    expect(
      await targetDatabase.select(targetDatabase.productNutritionValues).get(),
      isEmpty,
    );

    expect(
      await targetDatabase.select(targetDatabase.productNutritionImages).get(),
      isEmpty,
    );
  });

  test('ZIP revierte SQLite y limpia imágenes si falla un nutriente', () async {
    // 1. Preparar una fotografía local.
    final imageRoot = Directory(
      p.join(testDirectory.path, 'support', 'product_images'),
    );

    final image = File(p.join(imageRoot.path, 'rollback_origen.png'));

    final imageBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1Pe'
      'AAAADElEQVR4nGP4//8/AAX+Av4N70a4AAAAAElFTkSuQmCC',
    );

    await image.writeAsBytes(imageBytes);

    // 2. Crear un producto válido en la base de origen.
    final originalId = await sourceDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto prueba rollback',
        category: 'Perros',
        description: 'Verificar integridad de restauración',
        price: 19990,
        presentation: const Value('2 kg'),
        productImagePath: Value(image.path),
      ),
    );

    // 3. Agregar un nutriente válido.
    await sourceDatabase
        .into(sourceDatabase.productNutritionValues)
        .insert(
          ProductNutritionValuesCompanion.insert(
            productId: originalId,
            nutrientName: 'Proteínas',
            amount: 25,
            unit: '%',
            referenceBasis: const Value('Por 100 g'),
          ),
        );

    // 4. Generar un ZIP válido desde el servicio real.
    final zipFile = await CatalogBackupService(sourceDatabase).exportArchive();

    final zipBytes = await zipFile.readAsBytes();

    // 5. Crear un producto que debe conservarse.
    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto protegido',
        category: 'Gatos',
        description: 'Debe permanecer intacto',
        price: 12990,
      ),
    );

    // 6. Simular un fallo durante la inserción de nutrientes.
    // Este trigger existe solamente en SQLite temporal.
    await targetDatabase.customStatement('''
      CREATE TRIGGER bloquear_nutriente_test
      BEFORE INSERT ON product_nutrition_values
      BEGIN
        SELECT RAISE(ABORT, 'fallo_intencional_test');
      END;
    ''');

    // Registrar los archivos existentes antes de importar.
    final filesBefore = (await imageRoot.list().toList())
        .map((entry) => entry.path)
        .toSet();

    // 7. Intentar importar el ZIP.
    final importer = CatalogBackupService(targetDatabase);

    await expectLater(
      importer.importArchive(zipBytes),
      throwsA(isA<Exception>()),
    );

    // 8. Comprobar que SQLite revirtió la operación.
    final products = await targetDatabase.getAllProducts();

    expect(products, hasLength(1));
    expect(products.single.name, 'Producto protegido');
    expect(products.single.price, 12990);

    expect(
      await targetDatabase.select(targetDatabase.productNutritionValues).get(),
      isEmpty,
    );

    expect(
      await targetDatabase.select(targetDatabase.productNutritionImages).get(),
      isEmpty,
    );

    // 9. Comprobar que no quedaron imágenes importadas.
    final filesAfter = (await imageRoot.list().toList())
        .map((entry) => entry.path)
        .toSet();

    expect(filesAfter, filesBefore);

    // La imagen original de prueba debe seguir existiendo.
    expect(await image.exists(), isTrue);
    expect(await image.readAsBytes(), imageBytes);
  });
}
