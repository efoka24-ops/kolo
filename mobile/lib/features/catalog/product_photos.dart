import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/providers.dart';
import '../../core/db/database.dart';

/// Photo d'un produit (T049) : prise avec l'appareil photo, réduite, gardée sur ce téléphone seulement
/// (`products.photo_path`, jamais envoyée au serveur : pas de données mobiles consommées).
class ProductPhotos {
  ProductPhotos(this.db, {Future<String?> Function()? capture, Future<Directory> Function()? folder})
      : _capture = capture ?? _camera,
        _folder = folder ?? _documents;

  final KoloDatabase db;
  final Future<String?> Function() _capture;
  final Future<Directory> Function() _folder;

  static Future<String?> _camera() async =>
      (await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 800, maxHeight: 800, imageQuality: 70))?.path;

  static Future<Directory> _documents() => getApplicationDocumentsDirectory();

  /// Ouvre l'appareil photo ; renvoie le chemin provisoire de la photo, ou null si la personne annule.
  Future<String?> take() => _capture();

  /// Range la photo prise pour ce produit (remplace l'ancienne) et l'enregistre sur la fiche locale.
  Future<String> attach(String productId, String takenPath) async {
    final dir = Directory('${(await _folder()).path}/product_photos');
    await dir.create(recursive: true);
    final target = File('${dir.path}/$productId.jpg');
    await File(takenPath).copy(target.path);
    await FileImage(target).evict();
    await db.exec('UPDATE products SET photo_path = ? WHERE id = ?', [target.path, productId]);
    return target.path;
  }

  Future<void> remove(String productId) async {
    final path = await db.scalar('SELECT photo_path FROM products WHERE id = ?', [productId]) as String?;
    if (path != null) {
      final f = File(path);
      if (f.existsSync()) await f.delete();
      await FileImage(f).evict();
    }
    await db.exec('UPDATE products SET photo_path = NULL WHERE id = ?', [productId]);
  }
}

final productPhotosProvider = Provider((ref) => ProductPhotos(ref.watch(databaseProvider)));

/// Fichier de la photo s'il existe encore (une réinstallation efface les photos, pas les produits).
File? photoFile(Object? path) {
  if (path is! String || path.isEmpty) return null;
  final f = File(path);
  return f.existsSync() ? f : null;
}
