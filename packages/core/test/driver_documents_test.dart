import 'package:flutter_test/flutter_test.dart';
import 'package:tazu_core/tazu_core.dart';

/// `GET /drivers/me/documents/` as the Go backend returns it (trimmed).
Map<String, dynamic> overviewJson({String status = 'new', Map<String, dynamic>? nid}) => {
  'status': status,
  'review_note': status == 'rejected' ? 'National ID card (NID): blurry' : '',
  'vehicle_type': 'bike',
  'can_drive': status == 'approved',
  'blocked': status == 'approved' ? '' : 'Upload your documents',
  'missing': nid == null ? ['National ID card (NID)'] : <String>[],
  'documents': [
    {
      'key': 'nid',
      'title': 'National ID card (NID)',
      'hint': 'Both sides',
      'sides': ['front', 'back'],
      'number_label': 'NID number',
      'number_hint': '10, 13 or 17 digits',
      'has_expiry': false,
      'required_for': ['bike', 'car'],
      'vehicle': false,
      'required': true,
      'document': nid,
    },
    {
      'key': 'brta_enlistment',
      'title': 'BRTA ride-sharing enlistment',
      'hint': 'Optional',
      'sides': ['photo'],
      'has_expiry': true,
      'required_for': <String>[],
      'vehicle': true,
      'required': false,
      'document': null,
    },
  ],
};

void main() {
  test('a new driver with a missing document cannot submit', () {
    final v = DriverVerification.fromJson(overviewJson());
    expect(v.status, VerificationStatus.fresh);
    expect(v.canDrive, isFalse);
    expect(v.missing, ['National ID card (NID)']);
    expect(v.items.first.sides, [DocumentSide.front, DocumentSide.back]);
    expect(v.items.last.required, isFalse);
    expect(v.readyToSubmit, isFalse);
  });

  test('uploaded documents parse, and a rejected one blocks submitting', () {
    final nid = {
      'status': 'rejected',
      'number': '1234567890',
      'expired': false,
      'reject_reason': 'blurry',
      'files': [
        {'id': 4, 'side': 'front', 'content_type': 'image/jpeg'},
        {'id': 5, 'side': 'back', 'content_type': 'application/pdf'},
      ],
      'updated_at': '2026-12-17T05:00:00Z',
    };
    final v = DriverVerification.fromJson(overviewJson(status: 'rejected', nid: nid));
    expect(v.status, VerificationStatus.rejected);
    expect(v.reviewNote, contains('blurry'));
    final doc = v.items.first.document!;
    expect(doc.status, DocumentStatus.rejected);
    expect(doc.number, '1234567890');
    expect(doc.files.last.isPdf, isTrue);
    expect(v.items.first.needsAction, isTrue);
    expect(v.readyToSubmit, isFalse);

    final fixed = DriverVerification.fromJson(overviewJson(nid: {...nid, 'status': 'pending', 'reject_reason': ''}));
    expect(fixed.readyToSubmit, isTrue);
  });

  test('expiry dates go to the API as YYYY-MM-DD', () {
    expect(DocumentsApi.formatDate(DateTime(2027, 6, 3)), '2027-06-03');
    final expired = UploadedDocument.fromJson({
      'status': 'approved',
      'expires_on': '2026-01-31',
      'expired': true,
      'files': <Object>[],
    });
    expect(expired.expiresOn, DateTime(2026, 1, 31));
    expect(expired.expired, isTrue);
  });
}
