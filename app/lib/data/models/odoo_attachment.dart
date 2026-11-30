import 'package:flutter/foundation.dart';

enum AttachmentKind { image, audio, video, pdf, file }

/// Lightweight `ir.attachment` metadata used to render message attachments.
@immutable
class OdooAttachment {
  const OdooAttachment({
    required this.id,
    this.name = '',
    this.mimetype = '',
    this.fileSize = 0,
  });

  factory OdooAttachment.fromJson(Map<String, dynamic> json) {
    return OdooAttachment(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] is String ? json['name'] as String : '',
      mimetype: json['mimetype'] is String ? json['mimetype'] as String : '',
      fileSize: (json['file_size'] as num?)?.toInt() ?? 0,
    );
  }

  final int id;
  final String name;
  final String mimetype;
  final int fileSize;

  AttachmentKind get kind {
    final mime = mimetype.toLowerCase();
    if (mime.startsWith('image/') && !mime.contains('svg')) {
      return AttachmentKind.image;
    }
    if (mime.startsWith('audio/')) return AttachmentKind.audio;
    if (mime.startsWith('video/')) return AttachmentKind.video;
    if (mime == 'application/pdf') return AttachmentKind.pdf;
    return AttachmentKind.file;
  }

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toUpperCase();
  }

  String get readableSize {
    if (fileSize <= 0) return '';
    const units = <String>['B', 'KB', 'MB', 'GB'];
    var size = fileSize.toDouble();
    var unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit += 1;
    }
    return '${size.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'mimetype': mimetype,
        'file_size': fileSize,
      };

  /// Best-effort mimetype from a filename, so uploads are typed correctly in
  /// Odoo (which otherwise stores them as octet-stream).
  static String guessMimetype(String filename, {String fallback = 'application/octet-stream'}) {
    final dot = filename.lastIndexOf('.');
    if (dot < 0) return fallback;
    return _mimeByExtension[filename.substring(dot + 1).toLowerCase()] ?? fallback;
  }

  static const Map<String, String> _mimeByExtension = <String, String>{
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'gif': 'image/gif',
    'webp': 'image/webp',
    'heic': 'image/heic',
    'pdf': 'application/pdf',
    'm4a': 'audio/mp4',
    'mp3': 'audio/mpeg',
    'aac': 'audio/aac',
    'ogg': 'audio/ogg',
    'wav': 'audio/wav',
    'mp4': 'video/mp4',
    'mov': 'video/quicktime',
    'txt': 'text/plain',
    'csv': 'text/csv',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'zip': 'application/zip',
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OdooAttachment &&
        other.id == id &&
        other.name == name &&
        other.mimetype == mimetype &&
        other.fileSize == fileSize;
  }

  @override
  int get hashCode => Object.hash(id, name, mimetype, fileSize);
}
