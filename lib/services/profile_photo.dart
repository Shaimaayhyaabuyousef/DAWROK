import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

/// Largest stored photo. Firestore keeps it with the account, so it follows
/// the user to any phone without paid file storage.
const maxProfilePhotoBytes = 80000;

/// Square, small and without metadata (location, device), ready to store.
Uint8List compressProfilePhoto(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw StateError('Choose a supported JPEG or PNG photo.');
  }
  var picture = img.bakeOrientation(decoded);
  final side =
      picture.width < picture.height ? picture.width : picture.height;
  picture = img.copyCrop(
    picture,
    x: (picture.width - side) ~/ 2,
    y: (picture.height - side) ~/ 2,
    width: side,
    height: side,
  );
  for (final size in [360, 280, 200]) {
    final square = side > size
        ? img.copyResize(picture, width: size, height: size,
            interpolation: img.Interpolation.average)
        : picture;
    // A clean canvas drops any transparency and leftover metadata.
    final clean = img.Image(width: square.width, height: square.height)
      ..clear(img.ColorRgb8(255, 255, 255));
    img.compositeImage(clean, square);
    for (final quality in [82, 68, 52]) {
      final out = Uint8List.fromList(img.encodeJpg(clean, quality: quality));
      if (out.length <= maxProfilePhotoBytes) return out;
    }
  }
  throw StateError('This photo is too large. Choose a smaller photo.');
}

/// Profile photos for citizens and staff, and logos for facilities.
///
/// A person's photo is stored at users/{uid}/profile_photo/photo and only
/// its owner can read it. A facility logo is stored at
/// facilities/{fid}/logo/photo and signed-in users can see it in search
/// and on tickets.
class ProfilePhoto {
  ProfilePhoto._();
  static final instance = ProfilePhoto._();

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// The signed-in user's own photo; screens listen to it.
  final mine = ValueNotifier<Uint8List?>(null);
  String? _mineUid;
  Future<void>? _loadingMine;

  final _logos = <String, Future<Uint8List?>>{};
  final logoChanged = ValueNotifier<int>(0);

  DocumentReference<Map<String, dynamic>> _myDoc(String uid) =>
      _db.collection('users').doc(uid).collection('profile_photo').doc('photo');

  DocumentReference<Map<String, dynamic>> _logoDoc(String fid) =>
      _db.collection('facilities').doc(fid).collection('logo').doc('photo');

  static Uint8List? _bytes(Map<String, dynamic>? data) {
    final b = data?['bytes'];
    if (b is Blob) return b.bytes;
    return null;
  }

  /// Picks a photo with the camera or from the gallery, ready to save.
  Future<Uint8List?> pick(ImageSource source) async {
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 90,
      preferredCameraDevice: CameraDevice.front,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    if (await file.length() > 15000000) {
      throw StateError('Choose a photo smaller than 15 MB.');
    }
    return compute(compressProfilePhoto, await file.readAsBytes());
  }

  /// Loads the signed-in user's photo once per account.
  Future<void> loadMine() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      _mineUid = null;
      mine.value = null;
      return Future.value();
    }
    if (_mineUid == uid && _loadingMine != null) return _loadingMine!;
    _mineUid = uid;
    mine.value = null;
    return _loadingMine = () async {
      try {
        final snap = await _myDoc(uid).get();
        if (_mineUid == uid) mine.value = _bytes(snap.data());
      } catch (e) {
        debugPrint('Profile photo could not be loaded: $e');
        _loadingMine = null;
      }
    }();
  }

  Future<void> saveMine(Uint8List bytes) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Please sign in again.');
    await _myDoc(uid).set({
      'bytes': Blob(bytes),
      'contentType': 'image/jpeg',
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _mineUid = uid;
    _loadingMine = Future.value();
    mine.value = bytes;
  }

  Future<void> removeMine() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await _myDoc(uid).delete();
    mine.value = null;
  }

  /// A facility's logo, cached for this session; null when it has none.
  Future<Uint8List?> facilityLogo(String fid) {
    if (fid.isEmpty) return Future.value(null);
    return _logos[fid] ??= () async {
      try {
        return _bytes((await _logoDoc(fid).get()).data());
      } catch (_) {
        _logos.remove(fid);
        return null;
      }
    }();
  }

  Future<void> saveFacilityLogo(String fid, Uint8List bytes) async {
    await _logoDoc(fid).set({
      'bytes': Blob(bytes),
      'contentType': 'image/jpeg',
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _logos[fid] = Future.value(bytes);
    logoChanged.value++;
  }

  Future<void> removeFacilityLogo(String fid) async {
    await _logoDoc(fid).delete();
    _logos[fid] = Future.value(null);
    logoChanged.value++;
  }

  /// Forgets everything when the account changes.
  void clear() {
    _mineUid = null;
    _loadingMine = null;
    mine.value = null;
    _logos.clear();
  }
}
