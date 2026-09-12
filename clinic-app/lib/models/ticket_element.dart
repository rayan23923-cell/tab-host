enum TicketElementType { text, image, dateTime, divider, variable, qrCode }

enum TicketAlignment { left, center, right }

class TicketElement {
  final String id;
  TicketElementType type;
  String data; // Text content, Image path, or DateTime format
  TicketAlignment alignment;
  bool isBold;
  double fontSize;
  bool isFullWidth;
  bool isInverted;
  bool isUnderlined;
  String prefix;
  String suffix;
  
  TicketElement({
    required this.id,
    required this.type,
    this.data = '',
    this.alignment = TicketAlignment.center,
    this.isBold = false,
    this.fontSize = 14.0,
    this.isFullWidth = false,
    this.isInverted = false,
    this.isUnderlined = false,
    this.prefix = '',
    this.suffix = '',
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.index,
    'data': data,
    'alignment': alignment.index,
    'isBold': isBold,
    'fontSize': fontSize,
    'isFullWidth': isFullWidth,
    'isInverted': isInverted,
    'isUnderlined': isUnderlined,
    'prefix': prefix,
    'suffix': suffix,
  };

  factory TicketElement.fromJson(Map<String, dynamic> json) => TicketElement(
    id: json['id'],
    type: TicketElementType.values[json['type']],
    data: json['data'],
    alignment: TicketAlignment.values[json['alignment']],
    isBold: json['isBold'] ?? false,
    fontSize: (json['fontSize'] ?? 14.0).toDouble(),
    isFullWidth: json['isFullWidth'] ?? false,
    isInverted: json['isInverted'] ?? false,
    isUnderlined: json['isUnderlined'] ?? false,
    prefix: json['prefix'] ?? '',
    suffix: json['suffix'] ?? '',
  );

  TicketElement copyWith({
    String? data,
    TicketAlignment? alignment,
    bool? isBold,
    double? fontSize,
    bool? isFullWidth,
    bool? isInverted,
    bool? isUnderlined,
  }) {
    return TicketElement(
      id: id,
      type: type,
      data: data ?? this.data,
      alignment: alignment ?? this.alignment,
      isBold: isBold ?? this.isBold,
      fontSize: fontSize ?? this.fontSize,
      isFullWidth: isFullWidth ?? this.isFullWidth,
      isInverted: isInverted ?? this.isInverted,
      isUnderlined: isUnderlined ?? this.isUnderlined,
      prefix: prefix ?? this.prefix,
      suffix: suffix ?? this.suffix,
    );
  }
}
