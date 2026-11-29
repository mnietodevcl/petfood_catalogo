import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/database/app_database.dart';

/// Servicio de exportación e importación local.
///
/// CSV: datos principales compatibles con Excel.
/// ZIP: productos, nutrientes e imágenes.
///
/// No utiliza Firebase Storage ni sincronización cloud.
class CatalogBackupService {
  CatalogBackupService(this._db);

  final AppDatabase _db;

  static const int _version = 1;
  static const int _maxZipBytes = 100 * 1024 * 1024;
  static const int _maxExtractedBytes = 220 * 1024 * 1024;
  static const int _maxMediaBytes = 20 * 1024 * 1024;

  final Csv _csv = Csv(
    fieldDelimiter: ';',
    lineDelimiter: '\n',
    dynamicTyping: false,
  );

  String _encodeCsv(List<List<dynamic>> rows) {
    return '\uFEFF${_csv.encode(rows)}';
  }

  List<List<dynamic>> _decodeCsv(String text) {
    return _csv.decode(text.replaceFirst('\uFEFF', ''));
  }

  // ==========================================================
  // EXPORTAR PRODUCTOS A CSV
  // ==========================================================

  Future<File> exportProductsCsv() async {
    final products = await _db.getAllProducts();

    final rows = <List<dynamic>>[
      [
        'nombre',
        'categoria',
        'descripcion',
        'precio_clp',
        'presentacion',
        'foto_url',
      ],
    ];

    for (final item in products) {
      rows.add([
        _safeExcelText(item.name),
        _safeExcelText(item.category),
        _safeExcelText(item.description),
        item.price,
        _safeExcelText(item.presentation ?? ''),
        item.productImageUrl ?? '',
      ]);
    }

    final directory = await getTemporaryDirectory();

    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');

    final file = File(p.join(directory.path, 'PetFood_Catalogo_$stamp.csv'));

    return file.writeAsBytes(utf8.encode(_encodeCsv(rows)), flush: true);
  }

  // ==========================================================
  // IMPORTAR PRODUCTOS DESDE CSV
  // ==========================================================

  Future<CatalogImportResult> importProductsCsv(List<int> bytes) async {
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      throw const FormatException('CSV vacío o de más de 10 MB.');
    }

    final decoded = _decodeCsv(utf8.decode(bytes));

    final expected = [
      'nombre',
      'categoria',
      'descripcion',
      'precio_clp',
      'presentacion',
      'foto_url',
    ];

    if (decoded.isEmpty ||
        decoded.first.map((e) => e.toString()).join('|') !=
            expected.join('|')) {
      throw const FormatException(
        'Columnas CSV incorrectas. '
        'Usa un archivo exportado por PetFood.',
      );
    }

    final rows = <List<String>>[];

    for (final item in decoded.skip(1)) {
      if (item.length != 6) {
        throw const FormatException('Una fila CSV tiene columnas incompletas.');
      }

      final row = item.map((e) => e.toString()).toList();

      if (_restoreExcelText(row[0]).trim().isEmpty ||
          _restoreExcelText(row[1]).trim().isEmpty) {
        throw const FormatException('Hay un producto sin nombre o categoría.');
      }

      _parsePrice(row[3]);

      if (row[5].isNotEmpty) {
        _validateUrl(row[5]);
      }

      rows.add(row);
    }

    // Evitar productos repetidos.
    final existing = await _db.getAllProducts();

    final existingKeys = existing
        .map(
          (product) => _productKey(
            product.name,
            product.category,
            product.presentation ?? '',
          ),
        )
        .toSet();

    final toAdd = <List<String>>[];
    var skipped = 0;

    for (final row in rows) {
      final key = _productKey(
        _restoreExcelText(row[0]),
        _restoreExcelText(row[1]),
        _restoreExcelText(row[4]),
      );

      if (existingKeys.add(key)) {
        toAdd.add(row);
      } else {
        skipped++;
      }
    }

    // Guardar todos los productos en una transacción.
    await _db.transaction(() async {
      for (final row in toAdd) {
        await _db.createProduct(
          ProductsCompanion.insert(
            name: _restoreExcelText(row[0]),
            category: _restoreExcelText(row[1]),
            description: _restoreExcelText(row[2]),
            price: _parsePrice(row[3]),
            presentation: Value(_nullIfEmpty(_restoreExcelText(row[4]))),
            productImageUrl: Value(_nullIfEmpty(row[5])),
          ),
        );
      }
    });

    return CatalogImportResult(added: toAdd.length, skipped: skipped);
  }

  // ==========================================================
  // EXPORTAR RESPALDO COMPLETO ZIP
  // ==========================================================

  Future<File> exportArchive() async {
    final products = await _db.getAllProducts();

    final archive = Archive();

    final productRows = <List<dynamic>>[
      [
        'id',
        'nombre',
        'categoria',
        'descripcion',
        'precio_clp',
        'presentacion',
        'foto_principal',
        'fecha_creacion',
        'fecha_edicion',
      ],
    ];

    final nutrientsRows = <List<dynamic>>[
      [
        'producto_id',
        'nutriente',
        'cantidad',
        'unidad',
        'referencia',
        'calificador',
        'orden',
      ],
    ];

    final imagesRows = <List<dynamic>>[
      ['producto_id', 'imagen', 'orden'],
    ];

    for (final product in products) {
      // Fotografía principal.
      final primaryRef = await _exportImageReference(
        archive,
        localPath: product.productImagePath,
        webUrl: product.productImageUrl,
        key: 'principal_${product.id}',
      );

      productRows.add([
        product.id,
        _safeExcelText(product.name),
        _safeExcelText(product.category),
        _safeExcelText(product.description),
        product.price,
        _safeExcelText(product.presentation ?? ''),
        primaryRef,
        product.createdAt.toIso8601String(),
        product.updatedAt.toIso8601String(),
      ]);

      // Obtener los nutrientes.
      final nutrients =
          await (_db.select(_db.productNutritionValues)
                ..where((row) => row.productId.equals(product.id))
                ..orderBy([(row) => OrderingTerm.asc(row.sortOrder)]))
              .get();

      for (final item in nutrients) {
        nutrientsRows.add([
          product.id,
          _safeExcelText(item.nutrientName),
          item.amount,
          _safeExcelText(item.unit),
          _safeExcelText(item.referenceBasis ?? ''),
          _safeExcelText(item.qualifier ?? ''),
          item.sortOrder,
        ]);
      }

      // Obtener fotografías nutricionales.
      final images =
          await (_db.select(_db.productNutritionImages)
                ..where((row) => row.productId.equals(product.id))
                ..orderBy([(row) => OrderingTerm.asc(row.sortOrder)]))
              .get();

      for (final item in images) {
        final imageRef = await _exportImageReference(
          archive,
          localPath: item.imagePath,
          webUrl: item.imageUrl,
          key: 'nutricion_${product.id}_${item.id}',
        );

        imagesRows.add([product.id, imageRef, item.sortOrder]);
      }
    }

    // Incorporar los CSV al archivo ZIP.
    archive.addFile(
      ArchiveFile.bytes('productos.csv', utf8.encode(_encodeCsv(productRows))),
    );

    archive.addFile(
      ArchiveFile.bytes(
        'nutrientes.csv',
        utf8.encode(_encodeCsv(nutrientsRows)),
      ),
    );

    archive.addFile(
      ArchiveFile.bytes(
        'fotos_nutricionales.csv',
        utf8.encode(_encodeCsv(imagesRows)),
      ),
    );

    // Metadatos del respaldo.
    archive.addFile(
      ArchiveFile.string(
        'metadata.json',
        jsonEncode({
          'app': 'petfood_catalogo',
          'format_version': _version,
          'exported_at': DateTime.now().toUtc().toIso8601String(),
          'product_count': products.length,
        }),
      ),
    );

    // Crear ZIP.
    final zipBytes = ZipEncoder().encodeBytes(archive);

    if (zipBytes.length > _maxZipBytes) {
      throw const FormatException('El respaldo supera los 100 MB permitidos.');
    }

    final temporary = await getTemporaryDirectory();

    final timestamp = DateTime.now().toIso8601String().replaceAll(':', '-');

    final file = File(
      p.join(temporary.path, 'PetFood_Catalogo_$timestamp.zip'),
    );

    return file.writeAsBytes(zipBytes, flush: true);
  }

  // ==========================================================
  // AGREGAR IMÁGENES LOCALES AL ZIP
  // ==========================================================

  Future<String> _exportImageReference(
    Archive archive, {
    required String? localPath,
    required String? webUrl,
    required String key,
  }) async {
    final path = localPath?.trim() ?? '';
    final url = webUrl?.trim() ?? '';

    if (path.isEmpty && url.isEmpty) {
      return '';
    }

    // Las imágenes de internet mantienen su URL.
    if (path.isEmpty) {
      _validateUrl(url);
      return url;
    }

    final applicationSupport = await getApplicationSupportDirectory();

    final imagesRoot = p.normalize(
      p.join(applicationSupport.path, 'product_images'),
    );

    final normalized = p.normalize(path);

    // Evitar leer archivos fuera de la aplicación.
    if (!p.isWithin(imagesRoot, normalized)) {
      throw FormatException('Imagen fuera de la carpeta de la app: $key');
    }

    final image = File(normalized);

    if (!await image.exists()) {
      throw FormatException('No se encontró una fotografía local: $key');
    }

    final bytes = await image.readAsBytes();

    if (bytes.length > _maxMediaBytes) {
      throw FormatException('Una fotografía supera los 20 MB: $key');
    }

    final extension = p.extension(normalized).toLowerCase();

    if (!{'.jpg', '.jpeg', '.png', '.webp'}.contains(extension)) {
      throw FormatException('Formato de imagen no admitido: $key');
    }

    final entryName = 'imagenes/$key$extension';

    archive.addFile(ArchiveFile.bytes(entryName, bytes));

    return entryName;
  }

  // ==========================================================
  // IMPORTAR RESPALDO COMPLETO ZIP
  // ==========================================================

  Future<CatalogImportResult> importArchive(List<int> zipBytes) async {
    if (zipBytes.isEmpty || zipBytes.length > _maxZipBytes) {
      throw const FormatException('El archivo está vacío o supera los 100 MB.');
    }

    final archive = ZipDecoder().decodeBytes(
      zipBytes,
      verify: true,
      throwOnError: true,
    );

    final entries = <String, ArchiveFile>{};
    var totalSize = 0;

    // Validar el contenido del ZIP.
    for (final file in archive.files) {
      if (!file.isFile ||
          file.isSymbolicLink ||
          entries.containsKey(file.name)) {
        throw const FormatException(
          'El archivo incluye entradas no admitidas.',
        );
      }

      totalSize += file.size;

      if (totalSize > _maxExtractedBytes) {
        throw const FormatException(
          'El respaldo descomprimido es demasiado grande.',
        );
      }

      if (file.name.startsWith('imagenes/') && file.size > _maxMediaBytes) {
        throw const FormatException('Una imagen supera los 20 MB.');
      }

      entries[file.name] = file;
    }

    // Validar metadatos.
    final metaFile = entries['metadata.json'];

    if (metaFile == null) {
      throw const FormatException('Falta metadata.json.');
    }

    final metadata = jsonDecode(utf8.decode(metaFile.readBytes()!));

    if (metadata is! Map ||
        metadata['app'] != 'petfood_catalogo' ||
        metadata['format_version'] != _version) {
      throw const FormatException(
        'El archivo no corresponde a un respaldo compatible.',
      );
    }

    // Leer los tres CSV.
    final products = _readCsv(entries, 'productos.csv', 9);

    final nutrients = _readCsv(entries, 'nutrientes.csv', 7);

    final photos = _readCsv(entries, 'fotos_nutricionales.csv', 3);

    // Validar productos.
    final productIds = <int>{};

    for (final row in products) {
      final id = _parseInt(row[0]);

      if (id <= 0 || !productIds.add(id)) {
        throw const FormatException('IDs de productos inválidos o repetidos.');
      }

      if (_restoreExcelText(row[1]).trim().isEmpty ||
          _restoreExcelText(row[2]).trim().isEmpty) {
        throw const FormatException('Hay productos sin nombre o categoría.');
      }

      _parsePrice(row[4]);
      _checkImageReference(row[6], entries);

      if (DateTime.tryParse(row[7]) == null ||
          DateTime.tryParse(row[8]) == null) {
        throw const FormatException('Fechas de productos inválidas.');
      }
    }

    // Validar valores nutricionales.
    for (final row in nutrients) {
      if (!productIds.contains(_parseInt(row[0]))) {
        throw const FormatException(
          'Un nutriente apunta a un producto inexistente.',
        );
      }

      final amount = double.tryParse(row[2]);

      if (amount == null ||
          !amount.isFinite ||
          amount < 0 ||
          row[1].trim().isEmpty ||
          row[3].trim().isEmpty ||
          row[4].trim().isEmpty) {
        throw const FormatException('Hay nutrientes inválidos en el respaldo.');
      }

      _parseInt(row[6]);
    }

    // Validar fotografías nutricionales.
    for (final row in photos) {
      if (!productIds.contains(_parseInt(row[0]))) {
        throw const FormatException(
          'Una foto apunta a un producto inexistente.',
        );
      }

      _checkImageReference(row[1], entries);

      if (row[1].isEmpty) {
        throw const FormatException('Una fotografía no tiene archivo ni URL.');
      }

      _parseInt(row[2]);
    }

    // Detectar productos existentes.
    final existing = await _db.getAllProducts();

    final existingKeys = existing
        .map((e) => _productKey(e.name, e.category, e.presentation ?? ''))
        .toSet();

    final importable = <List<String>>[];
    var skipped = 0;

    for (final row in products) {
      final key = _productKey(
        _restoreExcelText(row[1]),
        _restoreExcelText(row[2]),
        _restoreExcelText(row[5]),
      );

      if (!existingKeys.add(key)) {
        skipped++;
      } else {
        importable.add(row);
      }
    }

    if (importable.isEmpty) {
      return CatalogImportResult(added: 0, skipped: skipped);
    }

    // Registrar archivos creados para poder limpiarlos
    // si ocurre algún error.
    final filesCreated = <File>[];
    final copiedImages = <String, String>{};

    try {
      final directory = await getApplicationSupportDirectory();

      final imageRoot = Directory(p.join(directory.path, 'product_images'));

      await imageRoot.create(recursive: true);

      var imageSequence = 0;

      // Recuperar las fotografías del respaldo.
      Future<String> resolveImage(String reference) async {
        if (reference.isEmpty || reference.startsWith('https://')) {
          return reference;
        }

        if (copiedImages.containsKey(reference)) {
          return copiedImages[reference]!;
        }

        final bytes = entries[reference]!.readBytes()!;
        final extension = p.extension(reference);

        final filename =
            'importado_${DateTime.now().microsecondsSinceEpoch}'
            '_${imageSequence++}$extension';

        final destination = File(p.join(imageRoot.path, filename));

        await destination.writeAsBytes(bytes, flush: true);

        filesCreated.add(destination);
        copiedImages[reference] = destination.path;

        return destination.path;
      }

      final importableIds = importable.map((row) => _parseInt(row[0])).toSet();

      // Copiar imágenes principales.
      for (final row in importable) {
        await resolveImage(row[6]);
      }

      // Copiar imágenes nutricionales.
      for (final row in photos) {
        if (importableIds.contains(_parseInt(row[0]))) {
          await resolveImage(row[1]);
        }
      }

      // Guardar todo en una sola transacción.
      await _db.transaction(() async {
        for (final row in importable) {
          final imageRef = row[6];

          final localImage = imageRef.startsWith('imagenes/')
              ? copiedImages[imageRef]
              : null;

          final imageUrl = imageRef.startsWith('https://') ? imageRef : null;

          // Crear el producto principal.
          final newId = await _db.createProduct(
            ProductsCompanion.insert(
              name: _restoreExcelText(row[1]),
              category: _restoreExcelText(row[2]),
              description: _restoreExcelText(row[3]),
              price: _parsePrice(row[4]),
              presentation: Value(_nullIfEmpty(_restoreExcelText(row[5]))),
              productImagePath: Value(localImage),
              productImageUrl: Value(imageUrl),
              createdAt: Value(DateTime.parse(row[7])),
              updatedAt: Value(DateTime.parse(row[8])),
            ),
          );

          final originalId = _parseInt(row[0]);

          // Recuperar nutrientes.
          final productNutrients = nutrients.where(
            (e) => _parseInt(e[0]) == originalId,
          );

          for (final nutrient in productNutrients) {
            await _db
                .into(_db.productNutritionValues)
                .insert(
                  ProductNutritionValuesCompanion.insert(
                    productId: newId,
                    nutrientName: _restoreExcelText(nutrient[1]),
                    amount: double.parse(nutrient[2]),
                    unit: _restoreExcelText(nutrient[3]),
                    referenceBasis: Value(_restoreExcelText(nutrient[4])),
                    qualifier: Value(
                      _nullIfEmpty(_restoreExcelText(nutrient[5])),
                    ),
                    sortOrder: Value(_parseInt(nutrient[6])),
                  ),
                );
          }

          // Recuperar fotografías nutricionales.
          final productPhotos = photos.where(
            (e) => _parseInt(e[0]) == originalId,
          );

          for (final photo in productPhotos) {
            final photoRef = photo[1];

            await _db
                .into(_db.productNutritionImages)
                .insert(
                  ProductNutritionImagesCompanion.insert(
                    productId: newId,
                    imagePath: Value(
                      photoRef.startsWith('imagenes/')
                          ? copiedImages[photoRef]
                          : null,
                    ),
                    imageUrl: Value(
                      photoRef.startsWith('https://') ? photoRef : null,
                    ),
                    sortOrder: Value(_parseInt(photo[2])),
                  ),
                );
          }
        }
      });

      return CatalogImportResult(added: importable.length, skipped: skipped);
    } catch (_) {
      // Si falla la importación, eliminar las fotografías
      // que se alcanzaron a copiar.
      for (final file in filesCreated) {
        try {
          if (await file.exists()) {
            await file.delete();
          }
        } catch (_) {
          // La limpieza de archivos es de mejor esfuerzo.
        }
      }

      rethrow;
    }
  }

  // ==========================================================
  // LEER Y VALIDAR CSV INTERNO DEL ZIP
  // ==========================================================

  List<List<String>> _readCsv(
    Map<String, ArchiveFile> entries,
    String name,
    int width,
  ) {
    final file = entries[name];

    if (file == null) {
      throw FormatException('Falta $name.');
    }

    // Encabezados oficiales del formato de respaldo v1.
    const expectedHeaders = <String, List<String>>{
      'productos.csv': [
        'id',
        'nombre',
        'categoria',
        'descripcion',
        'precio_clp',
        'presentacion',
        'foto_principal',
        'fecha_creacion',
        'fecha_edicion',
      ],
      'nutrientes.csv': [
        'producto_id',
        'nutriente',
        'cantidad',
        'unidad',
        'referencia',
        'calificador',
        'orden',
      ],
      'fotos_nutricionales.csv': ['producto_id', 'imagen', 'orden'],
    };

    final expected = expectedHeaders[name];

    // Rechazar nombres de archivos no reconocidos
    // o configuraciones inconsistentes.
    if (expected == null || expected.length != width) {
      throw FormatException('Formato CSV interno no reconocido: $name.');
    }

    final decoded = _decodeCsv(utf8.decode(file.readBytes()!));

    // Comprobar que exista el encabezado y que
    // tenga la cantidad correcta de columnas.
    if (decoded.isEmpty || decoded.first.length != width) {
      throw FormatException('Encabezados inválidos en $name.');
    }

    // Verificar nombre y orden de cada columna.
    for (var i = 0; i < expected.length; i++) {
      if (decoded.first[i].toString() != expected[i]) {
        throw FormatException(
          'Encabezados inválidos en $name. '
          'Se esperaba "${expected[i]}" '
          'en la columna ${i + 1}.',
        );
      }
    }

    final rows = <List<String>>[];

    // Validar que todas las filas tengan
    // la cantidad correcta de columnas.
    for (final row in decoded.skip(1)) {
      if (row.length != width) {
        throw FormatException('Fila inválida en $name.');
      }

      rows.add(row.map((value) => value.toString()).toList());
    }

    return rows;
  }

  // ==========================================================
  // VALIDAR REFERENCIAS DE IMÁGENES
  // ==========================================================

  void _checkImageReference(
    String reference,
    Map<String, ArchiveFile> entries,
  ) {
    if (reference.isEmpty) return;

    if (reference.startsWith('https://')) {
      _validateUrl(reference);
      return;
    }

    final expression = RegExp(r'^imagenes/[a-zA-Z0-9_]+\.(jpg|jpeg|png|webp)$');

    if (!expression.hasMatch(reference) || !entries.containsKey(reference)) {
      throw const FormatException('Una referencia de imagen no es válida.');
    }
  }

  void _validateUrl(String url) {
    final parsed = Uri.tryParse(url);

    if (parsed == null || parsed.scheme != 'https' || parsed.host.isEmpty) {
      throw const FormatException('Una URL de fotografía no es HTTPS válida.');
    }
  }

  // ==========================================================
  // VALIDACIONES DE NÚMEROS
  // ==========================================================

  int _parseInt(String value) {
    final result = int.tryParse(value);

    if (result == null || result < 0) {
      throw const FormatException('Entero inválido en el respaldo.');
    }

    return result;
  }

  double _parsePrice(String value) {
    final result = double.tryParse(value);

    if (result == null || !result.isFinite || result < 0) {
      throw const FormatException('Precio inválido en el respaldo.');
    }

    return result;
  }

  // ==========================================================
  // IDENTIFICAR PRODUCTOS DUPLICADOS
  // ==========================================================

  String _productKey(String name, String category, String presentation) {
    return '${name.trim().toLowerCase()}'
        '\u0000${category.trim().toLowerCase()}'
        '\u0000${presentation.trim().toLowerCase()}';
  }

  String? _nullIfEmpty(String value) {
    return value.isEmpty ? null : value;
  }

  // ==========================================================
  // PROTEGER CELDAS CSV CONTRA FÓRMULAS
  // ==========================================================

  String _safeExcelText(String value) {
    if (value.isEmpty) return '';

    final needsProtection = RegExp(r'^[=+@\-\t\r\n]').hasMatch(value);

    return needsProtection ? "'$value" : value;
  }

  String _restoreExcelText(String value) {
    if (value.length > 1 &&
        value.startsWith("'") &&
        RegExp(r'^[=+@\-\t\r\n]').hasMatch(value.substring(1))) {
      return value.substring(1);
    }

    return value;
  }
}

// ============================================================
// RESULTADO DE IMPORTACIÓN
// ============================================================

class CatalogImportResult {
  const CatalogImportResult({required this.added, required this.skipped});

  final int added;
  final int skipped;
}
