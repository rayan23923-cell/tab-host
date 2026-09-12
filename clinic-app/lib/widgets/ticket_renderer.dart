import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import '../providers/l10n_provider.dart';
import '../models/ticket_element.dart';
import '../models/ticket_template.dart';

class TicketRenderer extends StatelessWidget {
  final TicketTemplate template;
  final Map<String, String> data;
  final String? headerImageId;
  final String? footerImageId;
  final String? headerText;
  final String? footerText;

  const TicketRenderer({
    super.key,
    required this.template,
    required this.data,
    this.headerImageId,
    this.footerImageId,
    this.headerText,
    this.footerText,
  });

  @override
  Widget build(BuildContext context) {
    // elementList is now always template.elements since template is required
    final List<TicketElement> elementList = template.elements;
    
    // The null check for elementList is no longer strictly necessary here
    // as template is required, but template.elements could still be empty.
    // The new structure handles empty lists gracefully.
    
    L10nProvider? l10n;
    try {
      l10n = Provider.of<L10nProvider>(context, listen: false);
    } catch (_) {}
    
    final isArabic = l10n?.locale.languageCode == 'ar';

    return Directionality(
      textDirection: isArabic ? ui.TextDirection.rtl : ui.TextDirection.ltr,
      child: Container(
        width: 384, // Standard 58mm dots width
        padding: const EdgeInsets.all(16),
        color: Colors.white,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (headerImageId != null)
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Image.network(
                  'https://drive.google.com/uc?id=$headerImageId&export=download',
                  fit: BoxFit.contain,
                  height: 60,
                ),
              ),
            if (headerText != null && headerText!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                child: Text(
                  _substituteVariables(headerText!),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ...template.elements.map((element) => _buildElement(element)).toList(),
            if (footerText != null && footerText!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                child: Text(
                  _substituteVariables(footerText!),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 10, color: Colors.grey),
                ),
              ),
            if (footerImageId != null)
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Image.network(
                  'https://drive.google.com/uc?id=$footerImageId&export=download',
                  fit: BoxFit.contain,
                  height: 50,
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _substituteVariables(String text) {
    String result = text;
    data.forEach((key, value) {
      result = result.replaceAll('{$key}', value);
    });
    return result;
  }

  Widget _buildElement(TicketElement element) {
    TextAlign textAlign;
    switch (element.alignment) {
      case TicketAlignment.left: textAlign = TextAlign.left; break;
      case TicketAlignment.center: textAlign = TextAlign.center; break;
      case TicketAlignment.right: textAlign = TextAlign.right; break;
    }

    final textStyle = GoogleFonts.cairo(
      fontSize: element.fontSize,
      fontWeight: element.isBold ? FontWeight.bold : FontWeight.normal,
      decoration: element.isUnderlined ? TextDecoration.underline : null,
      color: element.isInverted ? Colors.white : Colors.black,
    );

    switch (element.type) {
      case TicketElementType.text:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
          decoration: element.isInverted 
              ? BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(2)) 
              : null,
          child: Text(
            _substituteVariables(element.data),
            textAlign: textAlign,
            style: textStyle,
          ),
        );
      case TicketElementType.image:
        if (!File(element.data).existsSync()) return const SizedBox.shrink();
        Alignment alignmentValue;
        switch (element.alignment) {
          case TicketAlignment.left: alignmentValue = Alignment.centerLeft; break;
          case TicketAlignment.center: alignmentValue = Alignment.center; break;
          case TicketAlignment.right: alignmentValue = Alignment.centerRight; break;
        }
        return Container(
          alignment: alignmentValue,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Image.file(
            File(element.data),
            width: element.isFullWidth ? double.infinity : 150,
            fit: element.isFullWidth ? BoxFit.fitWidth : BoxFit.contain,
          ),
        );
      case TicketElementType.dateTime:
        final formatted = DateFormat(element.data).format(DateTime.now());
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
          decoration: element.isInverted 
              ? BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(2)) 
              : null,
          child: Text(
            _substituteVariables(formatted),
            textAlign: textAlign,
            style: textStyle,
          ),
        );
      case TicketElementType.divider:
        return const Divider(color: Colors.black, thickness: 1);
      case TicketElementType.variable:
        String? rawValue = data[element.data];
        
        // Custom handling for prescription medications list
        if (element.data == 'medications' && data['medications_list'] != null) {
          rawValue = data['medications_list'];
        }

        if (rawValue == null || rawValue.isEmpty) {
          return const SizedBox.shrink();
        }

        final value = '${element.prefix}$rawValue${element.suffix}';

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
          decoration: element.isInverted 
              ? BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(2)) 
              : null,
          child: Text(
            value,
            textAlign: textAlign,
            style: textStyle,
          ),
        );
      case TicketElementType.qrCode:
        String qrData = data[element.data] ?? element.data;
        if (qrData.isEmpty) return const SizedBox.shrink();
        
        qrData = _substituteVariables('${element.prefix}$qrData${element.suffix}');
        Alignment qrAlignment;
        switch (element.alignment) {
          case TicketAlignment.left: qrAlignment = Alignment.centerLeft; break;
          case TicketAlignment.center: qrAlignment = Alignment.center; break;
          case TicketAlignment.right: qrAlignment = Alignment.centerRight; break;
        }
        return Container(
          alignment: qrAlignment,
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: QrImageView(
            data: qrData,
            version: QrVersions.auto,
            size: element.isFullWidth ? 300 : 150,
            backgroundColor: Colors.white,
          ),
        );
    }
  }
}
