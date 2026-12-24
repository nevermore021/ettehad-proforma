import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/models/models.dart';

List<dynamic> _readJsonList(String path) =>
    jsonDecode(File(path).readAsStringSync()) as List<dynamic>;

Map<String, dynamic> _readJsonMap(String path) =>
    Map<String, dynamic>.from(jsonDecode(File(path).readAsStringSync()) as Map);

List<Brand> testBrands() =>
    _readJsonList('assets/data/brands_default.json')
        .map((item) => Brand.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);

Map<String, Catalog> testCatalogs() {
  final result = <String, Catalog>{};
  for (final brand in testBrands()) {
    result[brand.slug] = Catalog.fromJson(
      _readJsonMap('assets/data/catalog.${brand.slug}.json'),
    );
  }
  return result;
}

Catalog testCatalog(String slug) =>
    Catalog.fromJson(_readJsonMap('assets/data/catalog.$slug.json'));

Map<String, dynamic> testAppConfigJson() =>
    _readJsonMap('assets/data/models_default.json');
