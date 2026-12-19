import 'package:flutter/material.dart';

enum InputKind { images, onePdf, manyPdfs }

/// The tools on the home screen, in the order shown.
enum Tool {
  imagesToPdf('Images to PDF', 'Turn photos into one PDF', Icons.photo_library_outlined, InputKind.images),
  merge('Merge', 'Join PDFs into one', Icons.join_full_outlined, InputKind.manyPdfs),
  split('Split', 'Take pages out of a PDF', Icons.call_split, InputKind.onePdf),
  organise('Organise', 'Reorder, rotate or delete pages', Icons.view_agenda_outlined, InputKind.onePdf),
  compress('Compress', 'Make a PDF smaller', Icons.compress, InputKind.onePdf),
  sign('Sign', 'Add your signature', Icons.draw_outlined, InputKind.onePdf),
  protect('Protect', 'Lock with a password', Icons.lock_outline, InputKind.onePdf),
  unlock('Unlock', 'Remove a password you know', Icons.lock_open_outlined, InputKind.onePdf),
  ocr('Text from scan', 'Make a scan searchable and copy its text', Icons.document_scanner_outlined, InputKind.onePdf),
  fillForm('Fill form', 'Type into a PDF form', Icons.edit_note, InputKind.onePdf),
  redact('Redact', 'Black out private details for good', Icons.format_color_fill, InputKind.onePdf),
  clean('Privacy clean', 'Remove author, GPS and hidden data', Icons.cleaning_services_outlined, InputKind.onePdf),
  pageNumbers('Page numbers', 'Number every page', Icons.format_list_numbered, InputKind.onePdf),
  watermark('Watermark', 'Write text across every page', Icons.branding_watermark_outlined, InputKind.onePdf);

  const Tool(this.title, this.subtitle, this.icon, this.input);

  final String title;
  final String subtitle;
  final IconData icon;
  final InputKind input;

  /// Words used in the button that starts the job.
  String get action => switch (this) {
        Tool.imagesToPdf => 'Make PDF',
        Tool.merge => 'Merge PDFs',
        Tool.split => 'Split PDF',
        Tool.organise => 'Save changes',
        Tool.compress => 'Compress',
        Tool.sign => 'Sign and save',
        Tool.protect => 'Lock PDF',
        Tool.unlock => 'Remove password',
        Tool.ocr => 'Read text',
        Tool.fillForm => 'Save filled form',
        Tool.redact => 'Redact and save',
        Tool.clean => 'Clean PDF',
        Tool.pageNumbers => 'Add page numbers',
        Tool.watermark => 'Add watermark',
      };

  /// Tools that can start from one PDF the user already has open.
  static List<Tool> get forOnePdf => values.where((t) => t.input != InputKind.images).toList();
}
