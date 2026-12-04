typedef WorkoutJson = Map<String, dynamic>;

class WorkoutSet {
  const WorkoutSet({required this.weightKg, required this.reps});
  final double weightKg;
  final int reps;
  factory WorkoutSet.fromJson(WorkoutJson json) => WorkoutSet(
    weightKg: (json['weightKg'] as num).toDouble(),
    reps: json['reps'] as int,
  );
  WorkoutJson toJson() => {'weightKg': weightKg, 'reps': reps};
  @override
  bool operator ==(Object other) =>
      other is WorkoutSet && other.weightKg == weightKg && other.reps == reps;
  @override
  int get hashCode => Object.hash(weightKg, reps);
}

class WorkoutExercise {
  const WorkoutExercise({
    required this.id,
    required this.name,
    this.note,
    required this.status,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAt,
  });
  final String id;
  final String name;
  final String? note;
  final String status;
  final int sortOrder;
  final String createdAt;
  final String updatedAt;
  factory WorkoutExercise.fromJson(WorkoutJson json) => WorkoutExercise(
    id: json['id'] as String,
    name: json['name'] as String,
    note: json['note'] as String?,
    status: json['status'] as String,
    sortOrder: json['sortOrder'] as int,
    createdAt: json['createdAt'] as String,
    updatedAt: json['updatedAt'] as String,
  );
}

class WorkoutComparison {
  const WorkoutComparison({
    required this.isFirstRecord,
    this.previousDate,
    this.previousVolumeKg,
    this.previousMaxWeightKg,
    this.previousTotalReps,
    this.previousSetCount,
    this.volumeDeltaKg,
    this.volumeDeltaPct,
    this.maxWeightDeltaKg,
    this.repsDelta,
    this.setCountDelta,
    required this.isVolumePr,
    required this.isMaxWeightPr,
  });
  final bool isFirstRecord;
  final String? previousDate;
  final double? previousVolumeKg;
  final double? previousMaxWeightKg;
  final int? previousTotalReps;
  final int? previousSetCount;
  final double? volumeDeltaKg;
  final double? volumeDeltaPct;
  final double? maxWeightDeltaKg;
  final int? repsDelta;
  final int? setCountDelta;
  final bool isVolumePr;
  final bool isMaxWeightPr;
  factory WorkoutComparison.fromJson(WorkoutJson json) => WorkoutComparison(
    isFirstRecord: json['isFirstRecord'] as bool,
    previousDate: json['previousDate'] as String?,
    previousVolumeKg: (json['previousVolumeKg'] as num?)?.toDouble(),
    previousMaxWeightKg: (json['previousMaxWeightKg'] as num?)?.toDouble(),
    previousTotalReps: json['previousTotalReps'] as int?,
    previousSetCount: json['previousSetCount'] as int?,
    volumeDeltaKg: (json['volumeDeltaKg'] as num?)?.toDouble(),
    volumeDeltaPct: (json['volumeDeltaPct'] as num?)?.toDouble(),
    maxWeightDeltaKg: (json['maxWeightDeltaKg'] as num?)?.toDouble(),
    repsDelta: json['repsDelta'] as int?,
    setCountDelta: json['setCountDelta'] as int?,
    isVolumePr: json['isVolumePr'] as bool,
    isMaxWeightPr: json['isMaxWeightPr'] as bool,
  );
  static const first = WorkoutComparison(
    isFirstRecord: true,
    isVolumePr: false,
    isMaxWeightPr: false,
  );
}

class WorkoutLogEntry {
  const WorkoutLogEntry({
    required this.id,
    this.exerciseId,
    required this.exerciseName,
    required this.exerciseArchived,
    required this.date,
    required this.timeZone,
    required this.sets,
    required this.setCount,
    required this.totalReps,
    required this.maxWeightKg,
    required this.totalVolumeKg,
    this.note,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    required this.comparison,
  });
  final String id;
  final String? exerciseId;
  final String exerciseName;
  final bool exerciseArchived;
  final String date;
  final String timeZone;
  final List<WorkoutSet> sets;
  final int setCount;
  final int totalReps;
  final double maxWeightKg;
  final double totalVolumeKg;
  final String? note;
  final int version;
  final String createdAt;
  final String updatedAt;
  final WorkoutComparison comparison;
  factory WorkoutLogEntry.fromJson(WorkoutJson json) => WorkoutLogEntry(
    id: json['id'] as String,
    exerciseId: json['exerciseId'] as String?,
    exerciseName: json['exerciseName'] as String,
    exerciseArchived: json['exerciseArchived'] as bool,
    date: json['date'] as String,
    timeZone: json['timeZone'] as String,
    sets: List.unmodifiable(
      (json['sets'] as List).cast<WorkoutJson>().map(WorkoutSet.fromJson),
    ),
    setCount: json['setCount'] as int,
    totalReps: json['totalReps'] as int,
    maxWeightKg: (json['maxWeightKg'] as num).toDouble(),
    totalVolumeKg: (json['totalVolumeKg'] as num).toDouble(),
    note: json['note'] as String?,
    version: json['version'] as int,
    createdAt: json['createdAt'] as String,
    updatedAt: json['updatedAt'] as String,
    comparison: WorkoutComparison.fromJson(json['comparison'] as WorkoutJson),
  );
}

class WorkoutPreviousHint {
  const WorkoutPreviousHint({
    required this.logId,
    required this.date,
    required this.sets,
    required this.setCount,
    required this.totalReps,
    required this.maxWeightKg,
    required this.totalVolumeKg,
  });
  final String logId;
  final String date;
  final List<WorkoutSet> sets;
  final int setCount;
  final int totalReps;
  final double maxWeightKg;
  final double totalVolumeKg;
  factory WorkoutPreviousHint.fromJson(WorkoutJson json) => WorkoutPreviousHint(
    logId: json['logId'] as String,
    date: json['date'] as String,
    sets: List.unmodifiable(
      (json['sets'] as List).cast<WorkoutJson>().map(WorkoutSet.fromJson),
    ),
    setCount: json['setCount'] as int,
    totalReps: json['totalReps'] as int,
    maxWeightKg: (json['maxWeightKg'] as num).toDouble(),
    totalVolumeKg: (json['totalVolumeKg'] as num).toDouble(),
  );
}

class WorkoutRecentDay {
  const WorkoutRecentDay({
    required this.date,
    required this.exerciseCount,
    required this.totalSets,
    required this.totalVolumeKg,
  });
  final String date;
  final int exerciseCount;
  final int totalSets;
  final double totalVolumeKg;
  factory WorkoutRecentDay.fromJson(WorkoutJson json) => WorkoutRecentDay(
    date: json['date'] as String,
    exerciseCount: json['exerciseCount'] as int,
    totalSets: json['totalSets'] as int,
    totalVolumeKg: (json['totalVolumeKg'] as num).toDouble(),
  );
}

class WorkoutWeekSummary {
  const WorkoutWeekSummary({
    required this.weekStart,
    required this.weekEnd,
    required this.trainingDays,
    required this.exerciseCheckins,
    required this.totalSets,
    required this.totalVolumeKg,
    required this.prCount,
  });
  final String weekStart;
  final String weekEnd;
  final int trainingDays;
  final int exerciseCheckins;
  final int totalSets;
  final double totalVolumeKg;
  final int prCount;
  factory WorkoutWeekSummary.fromJson(WorkoutJson json) => WorkoutWeekSummary(
    weekStart: json['weekStart'] as String,
    weekEnd: json['weekEnd'] as String,
    trainingDays: json['trainingDays'] as int,
    exerciseCheckins: json['exerciseCheckins'] as int,
    totalSets: json['totalSets'] as int,
    totalVolumeKg: (json['totalVolumeKg'] as num).toDouble(),
    prCount: json['prCount'] as int,
  );
}

class WorkoutWeekReview {
  const WorkoutWeekReview({
    required this.weekStart,
    required this.weekEnd,
    required this.previousWeekStart,
    required this.previousWeekEnd,
    required this.current,
    required this.previous,
    required this.entries,
  });
  final String weekStart;
  final String weekEnd;
  final String previousWeekStart;
  final String previousWeekEnd;
  final WorkoutWeekSummary current;
  final WorkoutWeekSummary previous;
  final List<WorkoutLogEntry> entries;
  factory WorkoutWeekReview.fromJson(WorkoutJson json) => WorkoutWeekReview(
    weekStart: json['weekStart'] as String,
    weekEnd: json['weekEnd'] as String,
    previousWeekStart: json['previousWeekStart'] as String,
    previousWeekEnd: json['previousWeekEnd'] as String,
    current: WorkoutWeekSummary.fromJson(json['current'] as WorkoutJson),
    previous: WorkoutWeekSummary.fromJson(json['previous'] as WorkoutJson),
    entries: List.unmodifiable(
      (json['entries'] as List).cast<WorkoutJson>().map(
        WorkoutLogEntry.fromJson,
      ),
    ),
  );
}

class WorkoutDashboard {
  const WorkoutDashboard({
    required this.date,
    required this.today,
    required this.timeZone,
    required this.exercises,
    required this.dayLogs,
    required this.previousByExercise,
    required this.recentDays,
    required this.weekReview,
  });
  final String date;
  final String today;
  final String timeZone;
  final List<WorkoutExercise> exercises;
  final List<WorkoutLogEntry> dayLogs;
  final Map<String, WorkoutPreviousHint> previousByExercise;
  final List<WorkoutRecentDay> recentDays;
  final WorkoutWeekReview weekReview;
  factory WorkoutDashboard.fromJson(WorkoutJson json) => WorkoutDashboard(
    date: json['date'] as String,
    today: json['today'] as String,
    timeZone: json['timeZone'] as String,
    exercises: List.unmodifiable(
      (json['exercises'] as List).cast<WorkoutJson>().map(
        WorkoutExercise.fromJson,
      ),
    ),
    dayLogs: List.unmodifiable(
      (json['dayLogs'] as List).cast<WorkoutJson>().map(
        WorkoutLogEntry.fromJson,
      ),
    ),
    previousByExercise: Map.unmodifiable(
      (json['previousByExercise'] as WorkoutJson).map(
        (k, v) => MapEntry(k, WorkoutPreviousHint.fromJson(v as WorkoutJson)),
      ),
    ),
    recentDays: List.unmodifiable(
      (json['recentDays'] as List).cast<WorkoutJson>().map(
        WorkoutRecentDay.fromJson,
      ),
    ),
    weekReview: WorkoutWeekReview.fromJson(json['weekReview'] as WorkoutJson),
  );
}

class WorkoutBestRecord {
  const WorkoutBestRecord({
    required this.valueKg,
    required this.date,
    required this.logId,
  });
  final double valueKg;
  final String date;
  final String logId;
  factory WorkoutBestRecord.fromJson(WorkoutJson json) => WorkoutBestRecord(
    valueKg: (json['valueKg'] as num).toDouble(),
    date: json['date'] as String,
    logId: json['logId'] as String,
  );
}

class WorkoutDetailSummary {
  const WorkoutDetailSummary({
    required this.totalSessions,
    required this.totalSets,
    this.bestVolume,
    this.bestMaxWeight,
    this.latestComparison,
  });
  final int totalSessions;
  final int totalSets;
  final WorkoutBestRecord? bestVolume;
  final WorkoutBestRecord? bestMaxWeight;
  final WorkoutComparison? latestComparison;
  factory WorkoutDetailSummary.fromJson(WorkoutJson json) =>
      WorkoutDetailSummary(
        totalSessions: json['totalSessions'] as int,
        totalSets: json['totalSets'] as int,
        bestVolume: json['bestVolume'] == null
            ? null
            : WorkoutBestRecord.fromJson(json['bestVolume'] as WorkoutJson),
        bestMaxWeight: json['bestMaxWeight'] == null
            ? null
            : WorkoutBestRecord.fromJson(json['bestMaxWeight'] as WorkoutJson),
        latestComparison: json['latestComparison'] == null
            ? null
            : WorkoutComparison.fromJson(
                json['latestComparison'] as WorkoutJson,
              ),
      );
}

class WorkoutExerciseDetail {
  const WorkoutExerciseDetail({
    required this.exercise,
    required this.summary,
    required this.history,
  });
  final WorkoutExercise exercise;
  final WorkoutDetailSummary summary;
  final List<WorkoutLogEntry> history;
  factory WorkoutExerciseDetail.fromJson(WorkoutJson json) =>
      WorkoutExerciseDetail(
        exercise: WorkoutExercise.fromJson(json['exercise'] as WorkoutJson),
        summary: WorkoutDetailSummary.fromJson(json['summary'] as WorkoutJson),
        history: List.unmodifiable(
          (json['history'] as List).cast<WorkoutJson>().map(
            WorkoutLogEntry.fromJson,
          ),
        ),
      );
}
