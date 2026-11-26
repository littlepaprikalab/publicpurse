import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/brief.dart';
import '../models/notice.dart';
import '../models/profile.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _d(DateTime? d) => d == null ? '' : '${_months[d.month - 1]} ${d.day}, ${d.year}';

/// The brief as a one-page memo PDF, with the app's own fonts (bundled, so it
/// works offline and handles curly quotes).
Future<List<int>> briefPdf(Brief b, Notice n, Profile p, DateTime today) async {
  Future<pw.Font> font(String f) async => pw.Font.ttf(await rootBundle.load('assets/fonts/$f'));
  final serif = await font('SourceSerif4-700.ttf');
  final serifItalic = await font('SourceSerif4-400Italic.ttf');
  final sans = await font('PublicSans-400.ttf');
  final sansBold = await font('PublicSans-700.ttf');
  final mono = await font('IBMPlexMono-400.ttf');

  const navy = PdfColor.fromInt(0xFF0E2A47);
  const muted = PdfColor.fromInt(0xFF4D5A6A);
  const gold = PdfColor.fromInt(0xFF7D5C0F);
  final stamp = switch (b.verdict) {
    Verdict.bid => const PdfColor.fromInt(0xFF17694A),
    Verdict.maybe => const PdfColor.fromInt(0xFF8A4B00),
    Verdict.pass => const PdfColor.fromInt(0xFF6B7684),
  };

  pw.TextStyle st(pw.Font f, double size, {PdfColor color = PdfColors.black}) => pw.TextStyle(font: f, fontSize: size, color: color);
  pw.Widget line(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(width: 50, child: pw.Text(k, style: st(mono, 9, color: muted))),
          pw.Expanded(child: pw.Text(v, style: st(sans, 10.5))),
        ]),
      );

  final doc = pw.Document(title: 'Bid brief: ${n.summary}', author: 'Public Purse');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.letter,
    margin: const pw.EdgeInsets.all(48),
    build: (_) => [
      pw.Row(children: [
        pw.Text('PUBLIC PURSE ', style: st(serif, 16, color: navy).copyWith(letterSpacing: 3)),
        pw.Text('MEMO', style: st(serif, 16, color: gold).copyWith(letterSpacing: 3)),
        pw.Spacer(),
        pw.Text(_d(today), style: st(mono, 9, color: muted)),
      ]),
      pw.SizedBox(height: 6),
      pw.Container(height: 3, decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: navy, width: 1.5), bottom: pw.BorderSide(color: navy, width: 0.5)))),
      pw.SizedBox(height: 10),
      line('TO', [p.name, p.business].where((x) => x.isNotEmpty).join(', ').isEmpty ? 'Owner' : [p.name, p.business].where((x) => x.isNotEmpty).join(', ')),
      line('FROM', 'Ember, bid analyst (AI)'),
      line('RE', b.headline.isEmpty ? n.summary : b.headline),
      line('NOTICE', [n.solNumber, n.placeShown, if (n.due != null) 'due ${_d(n.due)}'].where((x) => x.isNotEmpty).join(' · ')),
      pw.SizedBox(height: 12),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: stamp, width: 2)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text('EMBER RECOMMENDS', style: st(sansBold, 8, color: stamp).copyWith(letterSpacing: 2)),
          pw.Text(b.verdict.label(), style: st(serif, 28, color: stamp)),
          if (b.why.isNotEmpty) pw.Text(b.why, style: st(sans, 10, color: stamp)),
        ]),
      ),
      if (b.note.isNotEmpty) ...[pw.SizedBox(height: 6), pw.Text('Ember\'s note: ${b.note}', style: st(serifItalic, 11, color: muted))],
      if (b.risks.isNotEmpty) ...[
        pw.SizedBox(height: 10),
        for (final r in b.risks) pw.Text('${r.level.name.toUpperCase()}  ${r.text}', style: st(sans, 10)),
      ],
      pw.SizedBox(height: 16),
      pw.Text('Findings', style: st(serif, 14, color: navy)),
      pw.SizedBox(height: 6),
      for (final (i, f) in b.findings.indexed)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.SizedBox(width: 18, child: pw.Text('${i + 1}', style: st(mono, 10, color: gold))),
            pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text(f.text, style: st(sansBold, 10.5)),
                if (f.quote != null && f.verified) pw.Text('“${f.quote}”', style: st(serifItalic, 10.5, color: muted)),
                if (f.fromAttachment) pw.Text('“${f.quote}” (from the attachment; check it)', style: st(serifItalic, 10.5, color: muted)),
                if (!f.verified && !f.fromAttachment) pw.Text('Check this: the quote wasn\'t found in the notice.', style: st(sans, 9.5, color: const PdfColor.fromInt(0xFF8A4B00))),
              ]),
            ),
          ]),
        ),
      if (b.actions.isNotEmpty) ...[
        pw.SizedBox(height: 10),
        pw.Text('Action items', style: st(serif, 14, color: navy)),
        pw.SizedBox(height: 6),
        for (final a in b.actions)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 5),
            child: pw.Row(children: [
              pw.Container(width: 9, height: 9, decoration: pw.BoxDecoration(border: pw.Border.all(color: navy))),
              pw.SizedBox(width: 8),
              pw.Expanded(child: pw.Text(a.text + (a.detail.isEmpty ? '' : ' (${a.detail})'), style: st(sans, 10.5))),
              if (a.by != null) pw.Text('by ${_d(a.by)}', style: st(mono, 9, color: muted)),
            ]),
          ),
      ],
      pw.SizedBox(height: 14),
      for (final note in b.notes) pw.Text(note, style: st(sans, 9, color: muted)),
      pw.SizedBox(height: 10),
      pw.Text('You decide, price and submit. Not legal or pricing advice. Confirm every detail in the official notice${n.samUrl.isEmpty ? '' : ': ${n.samUrl}'}',
          style: st(sans, 9, color: muted)),
      pw.Text('Public Purse is an independent tool, not affiliated with SAM.gov or any agency.', style: st(sans, 9, color: muted)),
    ],
  ));
  return doc.save();
}

/// The brief as plain text, for sharing.
String briefText(Brief b, Notice n, DateTime today) {
  final buf = StringBuffer()
    ..writeln('Bid brief: ${b.headline.isEmpty ? n.summary : b.headline}')
    ..writeln('Ember recommends: ${b.verdict.label()}${b.why.isEmpty ? '' : ' (${b.why})'}')
    ..writeln([n.solNumber, n.placeShown, if (n.due != null) 'due ${_d(n.due)}'].where((x) => x.isNotEmpty).join(' · '))
    ..writeln();
  for (final f in b.findings) {
    buf.writeln('- ${f.text}${f.quote != null && f.verified ? ': "${f.quote}"' : f.verified ? '' : ' (check this)'}');
  }
  if (b.actions.isNotEmpty) {
    buf.writeln('\nNext moves:');
    for (final a in b.actions) {
      buf.writeln('[ ] ${a.text}${a.by == null ? '' : ' by ${_d(a.by)}'}');
    }
  }
  if (n.samUrl.isNotEmpty) buf.writeln('\n${n.samUrl}');
  buf.writeln('\nYou decide, price and submit. Made with Public Purse, an independent tool.');
  return buf.toString();
}
