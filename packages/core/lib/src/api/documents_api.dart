import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/driver_documents.dart';
import 'api_client.dart';

/// A picture picked for upload.
class PickedPicture {
  const PickedPicture({required this.bytes, required this.filename});

  final Uint8List bytes;
  final String filename;
}

/// The driver's documents: upload them, send them for review, see the result.
class DocumentsApi {
  DocumentsApi(this._api);

  final ApiClient _api;

  Future<DriverVerification> overview() async => DriverVerification.fromJson(await _api.get('/drivers/me/documents/'));

  /// Uploads (or replaces) document [type]: a picture per side, plus its number and expiry date when it has them.
  Future<UploadedDocument> upload(
    String type, {
    required Map<String, PickedPicture> pictures,
    String? number,
    DateTime? expiresOn,
  }) async {
    final form = FormData.fromMap({
      if (number != null && number.isNotEmpty) 'number': number,
      if (expiresOn != null) 'expires_on': formatDate(expiresOn),
      for (final e in pictures.entries) e.key: MultipartFile.fromBytes(e.value.bytes, filename: e.value.filename),
    });
    final res = await _api.postForm('/drivers/me/documents/$type', form);
    return UploadedDocument.fromJson(res['document'] as Map<String, dynamic>);
  }

  /// Sends the documents for review.
  Future<DriverVerification> submit() async =>
      DriverVerification.fromJson(await _api.post('/drivers/me/documents/submit'));

  /// One of the driver's uploaded pictures.
  Future<Uint8List> picture(int fileId) => _api.getBytes('/drivers/me/documents/files/$fileId');

  /// 2027-06-30
  static String formatDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
