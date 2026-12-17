/// Where a driver is with their documents.
enum VerificationStatus {
  /// Documents missing, or not yet submitted.
  fresh('new'),
  inReview('in_review'),
  approved('approved'),
  rejected('rejected');

  const VerificationStatus(this.wire);

  final String wire;

  static VerificationStatus parse(String? value) =>
      values.firstWhere((s) => s.wire == value, orElse: () => VerificationStatus.fresh);
}

enum DocumentStatus {
  pending,
  approved,
  rejected;

  static DocumentStatus parse(String? value) =>
      values.firstWhere((s) => s.name == value, orElse: () => DocumentStatus.pending);
}

/// The driver's documents page: `GET /drivers/me/documents/`.
class DriverVerification {
  const DriverVerification({
    required this.status,
    required this.canDrive,
    required this.items,
    this.required = true,
    this.reviewNote = '',
    this.blocked = '',
    this.missing = const [],
  });

  final VerificationStatus status;
  final String reviewNote;

  /// False until approved, and again once a required paper expires.
  final bool canDrive;

  /// False while the server doesn't make drivers register documents (they are optional).
  final bool required;

  /// Why the driver can't drive ("" when they can).
  final String blocked;

  /// Titles of the required documents not uploaded yet.
  final List<String> missing;
  final List<DocumentItem> items;

  /// Every required document is uploaded and none is rejected or expired.
  bool get readyToSubmit => items.every((i) => !i.required || (i.document != null && !i.needsAction));

  factory DriverVerification.fromJson(Map<String, dynamic> json) => DriverVerification(
    status: VerificationStatus.parse(json['status'] as String?),
    reviewNote: json['review_note'] as String? ?? '',
    canDrive: json['can_drive'] as bool? ?? false,
    required: json['required'] as bool? ?? true,
    blocked: json['blocked'] as String? ?? '',
    missing: (json['missing'] as List? ?? const []).cast<String>(),
    items: (json['documents'] as List? ?? const [])
        .map((e) => DocumentItem.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

/// Sides of a document's pictures.
abstract final class DocumentSide {
  static const front = 'front';
  static const back = 'back';
  static const photo = 'photo';

  static String label(String side) => switch (side) {
    front => 'Front side',
    back => 'Back side',
    _ => 'Photo',
  };
}

/// One row of the checklist: what is asked, and what the driver uploaded.
class DocumentItem {
  const DocumentItem({
    required this.key,
    required this.title,
    required this.hint,
    required this.sides,
    required this.required,
    this.numberLabel = '',
    this.numberHint = '',
    this.hasExpiry = false,
    this.document,
  });

  final String key;
  final String title;
  final String hint;
  final List<String> sides;
  final bool required;

  /// Empty when the document has no number.
  final String numberLabel;
  final String numberHint;
  final bool hasExpiry;
  final UploadedDocument? document;

  /// Rejected or expired: the driver has to upload it again.
  bool get needsAction => document != null && (document!.status == DocumentStatus.rejected || document!.expired);

  factory DocumentItem.fromJson(Map<String, dynamic> json) => DocumentItem(
    key: json['key'] as String,
    title: json['title'] as String,
    hint: json['hint'] as String? ?? '',
    sides: (json['sides'] as List).cast<String>(),
    required: json['required'] as bool? ?? false,
    numberLabel: json['number_label'] as String? ?? '',
    numberHint: json['number_hint'] as String? ?? '',
    hasExpiry: json['has_expiry'] as bool? ?? false,
    document: json['document'] == null ? null : UploadedDocument.fromJson(json['document'] as Map<String, dynamic>),
  );
}

class UploadedDocument {
  const UploadedDocument({
    required this.status,
    required this.files,
    this.number = '',
    this.expiresOn,
    this.expired = false,
    this.rejectReason = '',
  });

  final DocumentStatus status;
  final String number;
  final DateTime? expiresOn;
  final bool expired;
  final String rejectReason;
  final List<DocumentFile> files;

  factory UploadedDocument.fromJson(Map<String, dynamic> json) => UploadedDocument(
    status: DocumentStatus.parse(json['status'] as String?),
    number: json['number'] as String? ?? '',
    expiresOn: json['expires_on'] == null ? null : DateTime.parse(json['expires_on'] as String),
    expired: json['expired'] as bool? ?? false,
    rejectReason: json['reject_reason'] as String? ?? '',
    files: (json['files'] as List? ?? const []).map((e) => DocumentFile.fromJson(e as Map<String, dynamic>)).toList(),
  );
}

class DocumentFile {
  const DocumentFile({required this.id, required this.side, required this.contentType});

  final int id;
  final String side;
  final String contentType;

  bool get isPdf => contentType == 'application/pdf';

  factory DocumentFile.fromJson(Map<String, dynamic> json) => DocumentFile(
    id: json['id'] as int,
    side: json['side'] as String,
    contentType: json['content_type'] as String? ?? '',
  );
}
