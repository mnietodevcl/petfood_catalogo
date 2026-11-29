import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:petfood_catalogo/core/database/app_database.dart';
import 'package:petfood_catalogo/features/products/data/product_repository.dart';

void main() {
  group('Búsqueda, filtros y ordenamiento de productos', () {
    late AppDatabase database;
    late ProductRepository repository;
    late List<Product> products;

    // Crear productos en una base SQLite temporal.
    Future<Product> createTestProduct(
      String name,
      String category,
      double price,
    ) async {
      final id = await database.createProduct(
        ProductsCompanion.insert(
          name: name,
          category: category,
          description: 'Producto de prueba',
          price: price,
        ),
      );

      return (await database.getProductById(id))!;
    }

    setUp(() async {
      database = AppDatabase(NativeDatabase.memory());
      repository = ProductRepository(database);

      products = [
        await createTestProduct('Royal Canin', 'Perros', 32990),
        await createTestProduct('Pedigree Adulto', 'Perros', 18990),
        await createTestProduct('royal', 'Gatos', 25990),
        await createTestProduct('Super Royal', 'Gatos', 10990),
        await createTestProduct('Royal Select', 'Perros', 39990),
        await createTestProduct('Alimento Canario', 'Aves', 6990),
      ];
    });

    tearDown(() async {
      await database.close();
    });

    List<String> names(List<Product> items) {
      return items.map((product) => product.name).toList();
    }

    // PRUEBA 1: Búsqueda sin distinguir mayúsculas.
    test('Busca por nombre ignorando mayúsculas y espacios', () {
      final result = repository.filterProducts(products, search: '  RoYaL  ');

      expect(names(result), [
        'royal',
        'Royal Canin',
        'Royal Select',
        'Super Royal',
      ]);
    });

    // PRUEBA 2: Filtrado por categoría.
    test('Filtra categorías ignorando mayúsculas y espacios', () {
      final result = repository.filterProducts(
        products,
        category: '  pErRoS  ',
      );

      expect(names(result), ['Royal Canin', 'Pedigree Adulto', 'Royal Select']);
    });

    // PRUEBA 3: Combinar búsqueda con categoría.
    test('Combina búsqueda por nombre y categoría', () {
      final result = repository.filterProducts(
        products,
        search: 'ROYAL',
        category: 'Gatos',
      );

      expect(names(result), ['royal', 'Super Royal']);

      expect(result.every((product) => product.category == 'Gatos'), isTrue);
    });

    // PRUEBA 4: Prioridad de relevancia y empates.
    test('Ordena por relevancia y mantiene empates estables', () {
      final customOrder = [
        products[3], // Contiene Royal
        products[4], // Comienza con Royal
        products[0], // Comienza con Royal
        products[2], // Coincidencia exacta
      ];

      final result = repository.filterProducts(
        customOrder,
        search: 'royal',
        sortOrder: ProductSortOrder.relevance,
      );

      expect(names(result), [
        'royal',
        'Royal Select',
        'Royal Canin',
        'Super Royal',
      ]);
    });

    // PRUEBA 5: Ordenar por precio.
    test('Ordena por menor y mayor precio', () {
      final ascending = repository.filterProducts(
        products,
        sortOrder: ProductSortOrder.lowestPrice,
      );

      final descending = repository.filterProducts(
        products,
        sortOrder: ProductSortOrder.highestPrice,
      );

      expect(ascending.map((product) => product.price).toList(), [
        6990,
        10990,
        18990,
        25990,
        32990,
        39990,
      ]);

      expect(descending.map((product) => product.price).toList(), [
        39990,
        32990,
        25990,
        18990,
        10990,
        6990,
      ]);
    });

    // PRUEBA 6: Ordenar alfabéticamente.
    test('Ordena nombres sin distinguir mayúsculas', () {
      final result = repository.filterProducts(
        products,
        sortOrder: ProductSortOrder.name,
      );

      expect(names(result), [
        'Alimento Canario',
        'Pedigree Adulto',
        'royal',
        'Royal Canin',
        'Royal Select',
        'Super Royal',
      ]);
    });

    // PRUEBA 7: Catálogo vacío y sin coincidencias.
    test('Devuelve listas vacías cuando no existen resultados', () {
      expect(
        repository.filterProducts(products, search: 'Producto inexistente'),
        isEmpty,
      );

      expect(
        repository.filterProducts(products, category: 'Reptiles'),
        isEmpty,
      );

      expect(repository.filterProducts(<Product>[], search: 'Royal'), isEmpty);
    });

    // PRUEBA 8: No modificar la lista de entrada.
    test('Conserva la lista original y el orden sin búsqueda', () {
      final original = products.reversed.toList();
      final originalIds = original.map((p) => p.id).toList();

      final noSearch = repository.filterProducts(
        original,
        search: '   ',
        category: ' Todos ',
      );

      expect(noSearch.map((p) => p.id).toList(), originalIds);

      // Ejecutar operaciones que filtren y ordenen.
      repository.filterProducts(original, search: 'royal');

      repository.filterProducts(
        original,
        sortOrder: ProductSortOrder.lowestPrice,
      );

      // La lista proporcionada no debe alterarse.
      expect(original.map((p) => p.id).toList(), originalIds);
    });
  });
}
