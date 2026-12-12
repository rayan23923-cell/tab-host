import '../../models/ortho_record.dart';
import 'ortho_chart_view.dart';

/// Names shown for orthodontic items, wires and log lines, in Arabic or English.
class OrthoLabels {
  final bool isArabic;
  const OrthoLabels(this.isArabic);

  String _t(String ar, String en) => isArabic ? ar : en;

  String bracketMaterial(String? m) {
    switch (m) {
      case 'ceramic':
        return _t('خزفية', 'ceramic');
      case 'self_ligating':
        return _t('ذاتية الربط', 'self-ligating');
      default:
        return _t('معدنية', 'metal');
    }
  }

  String color(String? c) {
    switch (c) {
      case 'clear':
        return _t('شفاف', 'clear');
      case 'pink':
        return _t('وردي', 'pink');
      case 'red':
        return _t('أحمر', 'red');
      case 'blue':
        return _t('أزرق', 'blue');
      case 'green':
        return _t('أخضر', 'green');
      case 'purple':
        return _t('بنفسجي', 'purple');
      case 'orange':
        return _t('برتقالي', 'orange');
      case 'black':
        return _t('أسود', 'black');
      default:
        return _t('رمادي', 'grey');
    }
  }

  String elasticKind(String? k) {
    switch (k) {
      case OrthoElastic.class3:
        return _t('صنف ثالث', 'Class III');
      case OrthoElastic.box:
        return _t('صندوقي', 'box');
      case OrthoElastic.triangle:
        return _t('مثلث', 'triangle');
      case OrthoElastic.cross:
        return _t('متصالب', 'cross-bite');
      case OrthoElastic.vertical:
        return _t('عمودي', 'vertical');
      default:
        return _t('صنف ثاني', 'Class II');
    }
  }

  String force(String? f) {
    switch (f) {
      case 'light':
        return _t('خفيف', 'light');
      case 'heavy':
        return _t('قوي', 'heavy');
      default:
        return _t('متوسط', 'medium');
    }
  }

  String typeName(String type) {
    switch (type) {
      case OrthoItemType.bracket:
        return _t('حاصرة', 'Bracket');
      case OrthoItemType.band:
        return _t('طوق مع أنبوب', 'Band with tube');
      case OrthoItemType.chain:
        return _t('سلسلة مطاطية', 'Elastic chain');
      case OrthoItemType.coil:
        return _t('نابض لولبي', 'Coil spring');
      case OrthoItemType.elastic:
        return _t('مطاط بين الفكين', 'Inter-arch elastic');
      case OrthoItemType.ligature:
        return _t('ربط سلكي', 'Wire tie');
      case OrthoItemType.extraction:
        return _t('قلع مخطط', 'Planned extraction');
      case 'wire':
        return _t('سلك قوسي', 'Arch wire');
      default:
        return type;
    }
  }

  /// "حاصرة معدنية"، "سلسلة مطاطية رمادي"…
  String item(OrthoItem i) {
    switch (i.type) {
      case OrthoItemType.bracket:
        return isArabic
            ? 'حاصرة ${bracketMaterial(i.prop('material'))}${i.prop('hook') == 'yes' ? ' مع خطاف' : ''}'
            : '${bracketMaterial(i.prop('material'))} bracket${i.prop('hook') == 'yes' ? ' with hook' : ''}';
      case OrthoItemType.chain:
        return isArabic ? 'سلسلة مطاطية ${color(i.prop('color'))}' : '${color(i.prop('color'))} elastic chain';
      case OrthoItemType.coil:
        final closed = i.prop('kind') == 'closed';
        return isArabic ? 'نابض ${closed ? 'مغلق' : 'مفتوح'}' : '${closed ? 'Closed' : 'Open'} coil spring';
      case OrthoItemType.elastic:
        final details = [
          if ((i.prop('size') ?? '').isNotEmpty) '${i.prop('size')}"',
          force(i.prop('force')),
          color(i.prop('color')),
        ].join(' · ');
        return isArabic
            ? 'مطاط ${elasticKind(i.prop('kind'))} ($details)'
            : '${elasticKind(i.prop('kind'))} elastic ($details)';
      default:
        return typeName(i.type);
    }
  }

  String teeth(String type, List<int> teeth) {
    if (teeth.isEmpty) return '';
    if (teeth.length == 1) return '${teeth.first}';
    if (type == OrthoItemType.elastic) return teeth.join(isArabic ? '، ' : ', ');
    return isArabic ? '${teeth.first} إلى ${teeth.last}' : '${teeth.first} to ${teeth.last}';
  }

  String wire(OrthoWire w) => orthoWireName(w, isArabic: isArabic);

  String jaw(bool upper) => upper ? _t('علوي', 'upper') : _t('سفلي', 'lower');

  /// "(+) سلسلة مطاطية رمادي 33 إلى 43"
  String logLine(OrthoLogEntry e) {
    final sign = e.action == OrthoLogEntry.added
        ? '(+)'
        : (e.action == OrthoLogEntry.removed ? '(−)' : _t('(تغيير)', '(changed)'));
    if (e.kind == 'wire' && e.wire != null) {
      return '$sign ${wire(e.wire!)} ${jaw(e.upper ?? true)} ${teeth('wire', e.teeth)}';
    }
    return '$sign ${e.item == null ? typeName(e.kind) : item(e.item!)} ${teeth(e.kind, e.teeth)}';
  }
}
