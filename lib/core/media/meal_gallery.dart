import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../config/app_config.dart';
import '../models/meal_models.dart';
import '../network/secure_store.dart';
import '../state/app_state.dart';
import 'meal_photo_source_stub.dart'
    if (dart.library.io) 'meal_photo_source_io.dart';

export 'meal_photo_source_stub.dart'
    if (dart.library.io) 'meal_photo_source_io.dart'
    show releasePhotoSources;

final mealGalleryProvider = Provider((_) => MealGallery());

class RecoveredMealGallery {
  RecoveredMealGallery(this.date, this.mealType, this._files);
  final String date;
  final MealType mealType;
  List<XFile> _files;

  int get count => _files.length;
  List<XFile> takeFiles() {
    final files = _files;
    _files = [];
    return files;
  }
}

class MealGallery {
  MealGallery({ImagePicker? picker, bool? android})
    : _picker = picker ?? ImagePicker(),
      _android = android ?? hasAndroidPickerRecovery;

  static const _key = 'bodytrace.meal.gallery';
  final ImagePicker _picker;
  final bool _android;
  bool _busy = false;

  Future<List<XFile>> pick(MealPhotoSlot slot) async {
    if (!_android) return _picker.pickMultiImage();
    if (_busy) return [];
    _busy = true;
    try {
      final prefs = await AppPreferences.create();
      await prefs.setString(
        _key,
        jsonEncode([slot.owner, slot.date, slot.mealType.name]),
      );
      try {
        return await _picker.pickMultiImage();
      } finally {
        await prefs.remove(_key);
      }
    } finally {
      _busy = false;
    }
  }

  Future<RecoveredMealGallery?> recover(String owner, String today) async {
    if (!_android || _busy) return null;
    _busy = true;
    var files = <XFile>[];
    try {
      final prefs = await AppPreferences.create();
      final marker = prefs.getString(_key);
      final result = await _picker.retrieveLostData();
      files = result.files ?? [];
      await prefs.remove(_key);
      if (marker == null) return null;
      if (jsonDecode(marker) case [String account, String date, String meal]) {
        final type = MealType.values.where((m) => m.name == meal).firstOrNull;
        if (account == owner &&
            type != null &&
            !BizDate.isFuture(date, referenceToday: today)) {
          BizDate.parse(date);
          if (result.exception case final error?) throw error;
          if (files.isEmpty) return null;
          final recovered = RecoveredMealGallery(date, type, files);
          files = [];
          return recovered;
        }
      }
      return null;
    } finally {
      _busy = false;
      await releasePhotoSources(files);
    }
  }
}
