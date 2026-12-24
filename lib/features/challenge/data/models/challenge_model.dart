import '../../domain/entities/challenge.dart';
import '../../domain/entities/day_portion.dart';
import 'day_portion_model.dart';
import 'challenge_schema.dart';

class ChallengeModel extends Challenge {
  const ChallengeModel({
    required super.id,
    required super.startDate,
    required super.endDate,
    required super.portions,
    required super.reminderHour,
    required super.reminderMinute,
    super.isCompleted = false,
    required super.createdAt,
    super.totalDays,
    super.startJuz,
    super.kahfDay,
  });

  factory ChallengeModel.fromJson(Map<String, dynamic> raw) {
    final json = ChallengeSchema.upgrade(raw);
    final List<DayPortion> portionsList = (json['portions'] as List<dynamic>)
        .map<DayPortion>((e) => DayPortionModel.fromJson(e as Map<String, dynamic>))
        .toList();

    return ChallengeModel(
      id: json['id'] as String,
      startDate: DateTime.parse(json['startDate'] as String),
      endDate: DateTime.parse(json['endDate'] as String),
      portions: portionsList,
      reminderHour: json['reminderHour'] as int? ?? 19,
      reminderMinute: json['reminderMinute'] as int? ?? 0,
      isCompleted: json['isCompleted'] as bool? ?? false,
      createdAt: DateTime.parse(json['createdAt'] as String),
      totalDays: json['totalDays'] as int? ?? portionsList.length,
      startJuz: (json['startJuz'] as int? ?? 1).clamp(1, 30),
      kahfDay: json['kahfDay'] as int?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      ChallengeSchema.versionKey: ChallengeSchema.current,
      'id': id,
      'startDate': startDate.toIso8601String(),
      'endDate': endDate.toIso8601String(),
      'portions': portions
          .map((p) => DayPortionModel.fromEntity(p).toJson())
          .toList(),
      'reminderHour': reminderHour,
      'reminderMinute': reminderMinute,
      'isCompleted': isCompleted,
      'createdAt': createdAt.toIso8601String(),
      'totalDays': totalDays,
      'startJuz': startJuz,
      'kahfDay': ?kahfDay,
    };
  }

  factory ChallengeModel.fromEntity(Challenge entity) {
    return ChallengeModel(
      id: entity.id,
      startDate: entity.startDate,
      endDate: entity.endDate,
      portions: entity.portions,
      reminderHour: entity.reminderHour,
      reminderMinute: entity.reminderMinute,
      isCompleted: entity.isCompleted,
      createdAt: entity.createdAt,
      totalDays: entity.totalDays,
      startJuz: entity.startJuz,
      kahfDay: entity.kahfDay,
    );
  }

  ChallengeModel copyWithModel({
    String? id,
    DateTime? startDate,
    DateTime? endDate,
    List<DayPortion>? portions,
    int? reminderHour,
    int? reminderMinute,
    bool? isCompleted,
    DateTime? createdAt,
    int? totalDays,
    int? startJuz,
  }) {
    return ChallengeModel(
      id: id ?? this.id,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      portions: portions ?? this.portions,
      reminderHour: reminderHour ?? this.reminderHour,
      reminderMinute: reminderMinute ?? this.reminderMinute,
      isCompleted: isCompleted ?? this.isCompleted,
      createdAt: createdAt ?? this.createdAt,
      totalDays: totalDays ?? this.totalDays,
      startJuz: startJuz ?? this.startJuz,
      kahfDay: kahfDay,
    );
  }
}
