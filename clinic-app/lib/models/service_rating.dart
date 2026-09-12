import 'package:uuid/uuid.dart';

class ServiceRating {
  final String id;
  final String serviceName;
  final double rating; // 1 to 5
  final String comment;
  final DateTime date;

  ServiceRating({
    required this.id,
    required this.serviceName,
    required this.rating,
    this.comment = '',
    required this.date,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'serviceName': serviceName,
    'rating': rating,
    'comment': comment,
    'date': date.toIso8601String(),
  };

  factory ServiceRating.fromJson(Map<String, dynamic> json) => ServiceRating(
    id: json['id'],
    serviceName: json['serviceName'],
    rating: (json['rating'] as num).toDouble(),
    comment: json['comment'] ?? '',
    date: DateTime.parse(json['date']),
  );

  factory ServiceRating.create({
    required String serviceName,
    required double rating,
    String comment = '',
  }) => ServiceRating(
    id: const Uuid().v4(),
    serviceName: serviceName,
    rating: rating,
    comment: comment,
    date: DateTime.now(),
  );

  ServiceRating copyWith({
    String? id,
    String? serviceName,
    double? rating,
    String? comment,
    DateTime? date,
  }) {
    return ServiceRating(
      id: id ?? this.id,
      serviceName: serviceName ?? this.serviceName,
      rating: rating ?? this.rating,
      comment: comment ?? this.comment,
      date: date ?? this.date,
    );
  }
}
