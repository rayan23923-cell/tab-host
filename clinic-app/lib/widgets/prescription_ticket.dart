import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:qr_flutter/qr_flutter.dart';

import '../models/drug.dart';

/// Everything a printed prescription shows. Built once from the prescription being written or
/// reprinted, and used by both the thermal ticket and the A4/A5 PDF so the two never disagree.
class PrescriptionPrintInfo {
  final String id;
  final String patientName;
  final String age;
  final String sex;
  final String notes;
  final DateTime date;
  final List<Drug> drugs;
  final String clinicName;
  final String clinicAddress;
  final String clinicPhone;
  final String doctorName;
  final String headerText;
  final String footerText;
  final bool isArabic;

  const PrescriptionPrintInfo({
    required this.id,
    required this.patientName,
    required this.age,
    required this.sex,
    required this.notes,
    required this.date,
    required this.drugs,
    required this.clinicName,
    this.clinicAddress = '',
    this.clinicPhone = '',
    this.doctorName = '',
    this.headerText = '',
    this.footerText = '',
    this.isArabic = true,
  });

  /// Short number printed on the paper; the full id is in the QR code.
  String get shortId => id.length <= 6 ? id : id.substring(id.length - 6);

  /// What the history screen's QR scanner understands.
  String get qrData => 'PRESCRIPTION:$id';

  String tr(String ar, String en) => isArabic ? ar : en;

  /// Fills {$doctor_name}, {$patient_name}, {$clinic_name} and {$date} in the doctor's own
  /// header/footer text (set in Printing settings).
  String substitute(String text) => text
      .replaceAll('{\$doctor_name}', doctorName)
      .replaceAll('{\$patient_name}', patientName)
      .replaceAll('{\$clinic_name}', clinicName)
      .replaceAll('{\$date}', DateFormat('yyyy-MM-dd').format(date));
}

final _arabic = RegExp(r'[\u0600-\u06FF]');

/// Keeps a Latin drug name such as "Syrup 125mg/5ml (Panadol)" in left-to-right order when it
/// sits in a right-to-left paragraph, so brackets and units don't jump to the wrong end.
String ltrIfLatin(String text) => _arabic.hasMatch(text) ? text : '\u2066$text\u2069';

/// The built-in prescription layout for receipt printers: black on white, large clear type, one
/// numbered block per medicine. It needs no design work in the Ticket Designer, so printing a
/// prescription works out of the box.
class PrescriptionTicket extends StatelessWidget {
  final PrescriptionPrintInfo info;

  /// 384 dots for 58 mm paper, 576 for 80 mm.
  final double width;

  /// The doctor's letterhead / footer pictures (Printing settings), already downloaded.
  final Uint8List? headerImage;
  final Uint8List? footerImage;

  const PrescriptionTicket({super.key, required this.info, this.width = 384, this.headerImage, this.footerImage});

  static const _ink = Colors.black;

  TextStyle _style(double size, {bool bold = false, Color color = _ink}) => TextStyle(
        fontFamily: 'Cairo',
        fontSize: size,
        height: 1.35,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        color: color,
      );

  @override
  Widget build(BuildContext context) {
    final scale = width / 384;
    double s(double v) => v * scale;
    final header = info.substitute(info.headerText).trim();
    final footer = info.substitute(info.footerText).trim();

    return Directionality(
      textDirection: info.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        width: width,
        color: Colors.white,
        padding: EdgeInsets.symmetric(horizontal: s(14), vertical: s(16)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (headerImage != null)
              Padding(
                padding: EdgeInsets.only(bottom: s(6)),
                child: Image.memory(headerImage!, height: s(70), fit: BoxFit.contain),
              ),
            // Clinic
            Text(info.clinicName, textAlign: TextAlign.center, style: _style(s(24), bold: true)),
            if (info.doctorName.isNotEmpty)
              Text(info.tr('د. ${info.doctorName}', 'Dr. ${info.doctorName}'),
                  textAlign: TextAlign.center, style: _style(s(17), bold: true)),
            if (info.clinicAddress.isNotEmpty)
              Text(info.clinicAddress, textAlign: TextAlign.center, style: _style(s(13))),
            if (info.clinicPhone.isNotEmpty)
              Text(info.clinicPhone, textAlign: TextAlign.center, style: _style(s(13)),
                  textDirection: TextDirection.ltr),
            if (header.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: s(4)),
                child: Text(header, textAlign: TextAlign.center, style: _style(s(13))),
              ),
            SizedBox(height: s(8)),
            Container(height: s(3), color: _ink),
            SizedBox(height: s(8)),

            // Patient
            // The patient's name stands out: it's what the pharmacist and the patient look for first.
            Container(
              width: double.infinity,
              margin: EdgeInsets.only(bottom: s(4)),
              padding: EdgeInsets.symmetric(horizontal: s(8), vertical: s(6)),
              decoration: BoxDecoration(border: Border.all(color: _ink, width: s(2.5)), borderRadius: BorderRadius.circular(s(6))),
              child: Column(
                children: [
                  Text(info.tr('اسم المريض', 'Patient'), textAlign: TextAlign.center, style: _style(s(13))),
                  Text(
                    info.patientName.isEmpty ? '-' : info.patientName,
                    textAlign: TextAlign.center,
                    style: _style(s(24), bold: true),
                  ),
                ],
              ),
            ),
            Row(
              children: [
                Expanded(child: _row(info.tr('العمر', 'Age'), info.age.isEmpty ? '-' : info.age, s)),
                Expanded(child: _row(info.tr('الجنس', 'Sex'), info.sex.isEmpty ? '-' : info.sex, s)),
              ],
            ),
            Row(
              children: [
                Expanded(
                    child: _row(info.tr('التاريخ', 'Date'), DateFormat('yyyy/MM/dd').format(info.date), s,
                        ltrValue: true)),
                Expanded(child: _row(info.tr('رقم', 'No.'), info.shortId, s, ltrValue: true)),
              ],
            ),
            SizedBox(height: s(8)),

            // Rx title bar
            Container(
              color: _ink,
              padding: EdgeInsets.symmetric(horizontal: s(10), vertical: s(4)),
              child: Row(
                children: [
                  Text('Rx', textDirection: TextDirection.ltr, style: _style(s(22), bold: true, color: Colors.white).copyWith(fontStyle: FontStyle.italic, fontFamily: 'serif')),
                  SizedBox(width: s(10)),
                  Text(info.tr('الأدوية', 'Medications'), style: _style(s(17), bold: true, color: Colors.white)),
                  const Spacer(),
                  Text('${info.drugs.length}', style: _style(s(17), bold: true, color: Colors.white)),
                ],
              ),
            ),
            SizedBox(height: s(6)),

            // Medicines
            for (var i = 0; i < info.drugs.length; i++) _drug(i, info.drugs[i], s),

            // Notes
            if (info.notes.trim().isNotEmpty) ...[
              SizedBox(height: s(8)),
              Container(
                decoration: BoxDecoration(border: Border.all(color: _ink, width: s(1.5))),
                padding: EdgeInsets.all(s(8)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(info.tr('ملاحظات', 'Notes'), style: _style(s(14), bold: true)),
                    Text(info.notes.trim(), style: _style(s(14))),
                  ],
                ),
              ),
            ],

            // Signature + QR
            SizedBox(height: s(14)),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(info.tr('توقيع الطبيب', 'Doctor signature'), style: _style(s(13), bold: true)),
                      SizedBox(height: s(26)),
                      Container(height: s(1.5), color: _ink, margin: EdgeInsetsDirectional.only(end: s(20))),
                    ],
                  ),
                ),
                QrImageView(
                  data: info.qrData,
                  version: QrVersions.auto,
                  size: s(84),
                  padding: EdgeInsets.zero,
                  backgroundColor: Colors.white,
                ),
              ],
            ),
            if (footer.isNotEmpty) ...[
              SizedBox(height: s(10)),
              Text(footer, textAlign: TextAlign.center, style: _style(s(12))),
            ],
            if (footerImage != null)
              Padding(
                padding: EdgeInsets.only(top: s(8)),
                child: Image.memory(footerImage!, height: s(50), fit: BoxFit.contain),
              ),
            SizedBox(height: s(6)),
            Text(info.tr('نتمنى لكم الشفاء العاجل', 'Get well soon'),
                textAlign: TextAlign.center, style: _style(s(12))),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value, double Function(double) s, {bool bold = false, bool ltrValue = false}) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: s(1)),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: '$label: ', style: _style(s(14))),
          TextSpan(text: ltrValue ? '\u2066$value\u2069' : value, style: _style(s(bold ? 17 : 15), bold: true)),
        ]),
      ),
    );
  }

  Widget _drug(int index, Drug drug, double Function(double) s) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: s(6)),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.black26, width: s(1))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: s(26),
            height: s(26),
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _ink, width: s(1.5))),
            child: Text('${index + 1}', style: _style(s(13), bold: true)),
          ),
          SizedBox(width: s(8)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ltrIfLatin(drug.name), style: _style(s(16), bold: true)),
                if (drug.instructions.trim().isNotEmpty)
                  Text(drug.instructions.trim(), style: _style(s(14))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
