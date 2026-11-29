import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:petfood_catalogo/core/database/app_database.dart';
import 'package:petfood_catalogo/features/profile/data/catalog_backup_service.dart';

/// Rutas aisladas: nunca utiliza los archivos de la app instalada.
class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.root);

  final String root;

  @override
  Future<String?> getTemporaryPath() async => p.join(root, 'temporary');

  @override
  Future<String?> getApplicationSupportPath() async => p.join(root, 'support');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final originalPathProvider = PathProviderPlatform.instance;

  late Directory testDirectory;
  late AppDatabase sourceDatabase;
  late AppDatabase targetDatabase;

  // Para las pruebas de restauración se cierra el origen antes de abrir
  // una base de destino nueva, evitando dos AppDatabase abiertas a la vez.
  Future<void> openFreshTarget() async {
    await sourceDatabase.close();
    targetDatabase = AppDatabase(NativeDatabase.memory());
  }

  setUp(() async {
    testDirectory = await Directory.systemTemp.createTemp('petfood_zip_test_');
    await Directory(p.join(testDirectory.path, 'temporary'))
        .create(recursive: true);
    await Directory(p.join(testDirectory.path, 'support', 'product_images'))
        .create(recursive: true);

    PathProviderPlatform.instance = _TestPathProvider(testDirectory.path);

    // Las pruebas que no exportan desde un origen usan una sola base.
    sourceDatabase = AppDatabase(NativeDatabase.memory());
    targetDatabase = sourceDatabase;
  });

  tearDown(() async {
    // En todos los casos apunta a la única base que sigue abierta.
    await targetDatabase.close();
    PathProviderPlatform.instance = originalPathProvider;
    if (await testDirectory.exists()) {
      await testDirectory.delete(recursive: true);
    }
  });

  // ==========================================================
  // 1. Restauración ZIP: producto, nutrientes, imágenes y duplicados
  // ==========================================================
  test(
    'ZIP restaura un producto nuevo, nutrientes e imágenes locales',
    () async {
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

      final zipFile = await CatalogBackupService(sourceDatabase)
          .exportArchive();
      final zipBytes = await zipFile.readAsBytes();
      expect(zipBytes, isNotEmpty);

      // Origen cerrado antes de abrir destino; archivos ZIP ya exportados.
      await openFreshTarget();
      await targetDatabase.createProduct(
        ProductsCompanion.insert(
          name: 'Producto que ya existía',
          category: 'Gatos',
          description: 'No debe cambiar al importar',
          price: 9900,
        ),
      );

      final importer = CatalogBackupService(targetDatabase);
      final result = await importer.importArchive(zipBytes);
      expect(result.added, 1);
      expect(result.skipped, 0);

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
      expect(restored.productImagePath, isNotNull);
      expect(await File(restored.productImagePath!).readAsBytes(), pngBytes);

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

      final photos = await (targetDatabase.select(
        targetDatabase.productNutritionImages,
      )..where((row) => row.productId.equals(restored.id))).get();
      expect(photos, hasLength(2));
      final localPhoto = photos.singleWhere((photo) => photo.imagePath != null);
      expect(await File(localPhoto.imagePath!).readAsBytes(), pngBytes);
      expect(
        photos.singleWhere((photo) => photo.imageUrl != null).imageUrl,
        'https://example.com/nutricion.png',
      );
      expect(photos.every((photo) => photo.productId == restored.id), isTrue);

      final duplicateResult = await importer.importArchive(zipBytes);
      expect(duplicateResult.added, 0);
      expect(duplicateResult.skipped, 1);
      expect(await targetDatabase.getAllProducts(), hasLength(2));
      expect(
        await targetDatabase
            .select(targetDatabase.productNutritionValues)
            .get(),
        hasLength(2),
      );
      expect(
        await targetDatabase
            .select(targetDatabase.productNutritionImages)
            .get(),
        hasLength(2),
      );
    },
  );

  // ==========================================================
  // 2. ZIP inválido: conservar registros existentes
  // ==========================================================
  test('Un ZIP inválido no modifica la base de datos de destino', () async {
    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto protegido',
        category: 'Perros',
        description: 'Debe permanecer después del error',
        price: 12990,
      ),
    );
    await expectLater(
      CatalogBackupService(targetDatabase).importArchive([1, 2, 3, 4]),
      throwsA(isA<Exception>()),
    );
    final products = await targetDatabase.getAllProducts();
    expect(products, hasLength(1));
    expect(products.single.name, 'Producto protegido');
  });

  // ==========================================================
  // 3. Exportar CSV, importar y evitar duplicados
  // ==========================================================
  test('CSV importa productos nuevos y evita duplicados', () async {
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

    final csvFile = await CatalogBackupService(sourceDatabase)
        .exportProductsCsv();
    final csvBytes = await csvFile.readAsBytes();
    expect(csvBytes, isNotEmpty);

    await openFreshTarget();
    final importer = CatalogBackupService(targetDatabase);
    final result = await importer.importProductsCsv(csvBytes);
    expect(result.added, 1);
    expect(result.skipped, 0);

    final products = await targetDatabase.getAllProducts();
    expect(products, hasLength(1));
    final product = products.single;
    expect(product.name, 'Alimento CSV de prueba');
    expect(product.category, 'Gatos');
    expect(product.description, 'Alimento seco para gatos');
    expect(product.price, 18990);
    expect(product.presentation, '3 kg');
    expect(product.productImageUrl, 'https://example.com/alimento.jpg');

    final duplicateResult = await importer.importProductsCsv(csvBytes);
    expect(duplicateResult.added, 0);
    expect(duplicateResult.skipped, 1);
    expect(await targetDatabase.getAllProducts(), hasLength(1));
  });

  // ==========================================================
  // 4. CSV con encabezados incorrectos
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
    const invalidCsv =
        'nombre;categoria;precio_clp\n'
        'Producto inválido;Perros;9990\n';
    await expectLater(
      CatalogBackupService(targetDatabase)
          .importProductsCsv(utf8.encode(invalidCsv)),
      throwsA(isA<FormatException>()),
    );
    final products = await targetDatabase.getAllProducts();
    expect(products, hasLength(1));
    expect(products.single.name, 'Producto protegido');
    expect(products.single.price, 12990);
  });

  // ==========================================================
  // 5. CSV con precio inválido: sin importación parcial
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
    const invalidCsv =
        'nombre;categoria;descripcion;precio_clp;presentacion;foto_url\n'
        'Producto válido;Perros;Alimento seco;10990;2 kg;\n'
        'Producto incorrecto;Gatos;Alimento húmedo;precio-invalido;1 kg;\n';
    await expectLater(
      CatalogBackupService(targetDatabase)
          .importProductsCsv(utf8.encode(invalidCsv)),
      throwsA(isA<FormatException>()),
    );
    final products = await targetDatabase.getAllProducts();
    expect(products, hasLength(1));
    expect(products.single.name, 'Producto existente');
    expect(products.single.price, 15990);
  });

  // ==========================================================
  // 6. ZIP con encabezado incorrecto en productos.csv
  // ==========================================================
  test('ZIP rechaza encabezados internos incorrectos', () async {
    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto protegido',
        category: 'Perros',
        description: 'No debe modificarse',
        price: 12990,
      ),
    );
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'metadata.json',
          '{"app":"petfood_catalogo","format_version":1,"product_count":0}',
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
          'producto_id;nutriente;cantidad;unidad;referencia;calificador;orden\n',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'fotos_nutricionales.csv',
          'producto_id;imagen;orden\n',
        ),
      );
    await expectLater(
      CatalogBackupService(targetDatabase)
          .importArchive(ZipEncoder().encodeBytes(archive)),
      throwsA(isA<FormatException>()),
    );
    final products = await targetDatabase.getAllProducts();
    expect(products, hasLength(1));
    expect(products.single.name, 'Producto protegido');
  });

  // ==========================================================
  // 7. ZIP con imagen ausente
  // ==========================================================
  test('ZIP rechaza imágenes inexistentes sin modificar SQLite', () async {
    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto protegido',
        category: 'Perros',
        description: 'No debe modificarse',
        price: 12990,
      ),
    );
    final archive = Archive()
      ..addFile(
        ArchiveFile.string(
          'metadata.json',
          '{"app":"petfood_catalogo","format_version":1,"product_count":1}',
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
          'producto_id;nutriente;cantidad;unidad;referencia;calificador;orden\n',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'fotos_nutricionales.csv',
          'producto_id;imagen;orden\n',
        ),
      );
    // No agregamos imagenes/principal_1.png al ZIP intencionalmente.
    await expectLater(
      CatalogBackupService(targetDatabase)
          .importArchive(ZipEncoder().encodeBytes(archive)),
      throwsA(isA<FormatException>()),
    );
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
  });

  // ==========================================================
  // 8. Rollback SQLite y limpieza de archivos copiados
  // ==========================================================
  test('ZIP revierte SQLite y limpia imágenes si falla un nutriente', () async {
    final imageRoot = Directory(
      p.join(testDirectory.path, 'support', 'product_images'),
    );
    final image = File(p.join(imageRoot.path, 'rollback_origen.png'));
    final imageBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1Pe'
      'AAAADElEQVR4nGP4//8/AAX+Av4N70a4AAAAAElFTkSuQmCC',
    );
    await image.writeAsBytes(imageBytes);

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

    final zipFile = await CatalogBackupService(sourceDatabase).exportArchive();
    final zipBytes = await zipFile.readAsBytes();
    await openFreshTarget();

    await targetDatabase.createProduct(
      ProductsCompanion.insert(
        name: 'Producto protegido',
        category: 'Gatos',
        description: 'Debe permanecer intacto',
        price: 12990,
      ),
    );
    // Solo afecta la base temporal; fuerza el error dentro de la transacción.
    await targetDatabase.customStatement('''
      CREATE TRIGGER bloquear_nutriente_test
      BEFORE INSERT ON product_nutrition_values
      BEGIN
        SELECT RAISE(ABORT, 'fallo_intencional_test');
      END;
    ''');

    final filesBefore = (await imageRoot.list().toList())
        .map((entry) => entry.path)
        .toSet();

    await expectLater(
      CatalogBackupService(targetDatabase).importArchive(zipBytes),
      throwsA(isA<Exception>()),
    );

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
    final filesAfter = (await imageRoot.list().toList())
        .map((entry) => entry.path)
        .toSet();
    expect(filesAfter, filesBefore);
    expect(await image.exists(), isTrue);
    expect(await image.readAsBytes(), imageBytes);
  });
}
