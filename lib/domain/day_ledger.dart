import 'package:bearabletimesheet/domain/models.dart';

/// One project's rows on a day, after alphabetical sort.
class DayProjectGroup {
  const DayProjectGroup({
    required this.projectId,
    required this.projectName,
    required this.entries,
  });

  final String projectId;
  final String projectName;
  final List<TimeEntry> entries;

  int get totalMinutes =>
      entries.fold<int>(0, (sum, e) => sum + e.durationMinutes);
}

/// Alphabetical: project → category → description (case-insensitive).
List<TimeEntry> sortDayEntries(Iterable<TimeEntry> entries) {
  final out = [...entries];
  out.sort((a, b) {
    final byProject = a.projectName.toLowerCase().compareTo(
      b.projectName.toLowerCase(),
    );
    if (byProject != 0) return byProject;
    final byCategory = a.categoryName.toLowerCase().compareTo(
      b.categoryName.toLowerCase(),
    );
    if (byCategory != 0) return byCategory;
    final byDescription = a.description.toLowerCase().compareTo(
      b.description.toLowerCase(),
    );
    if (byDescription != 0) return byDescription;
    return a.id.compareTo(b.id);
  });
  return out;
}

/// Groups already-sorted day entries into project containing cards.
List<DayProjectGroup> groupDayEntriesByProject(List<TimeEntry> sorted) {
  if (sorted.isEmpty) return const [];
  final groups = <DayProjectGroup>[];
  String? currentId;
  String? currentName;
  var bucket = <TimeEntry>[];
  void flush() {
    final id = currentId;
    final name = currentName;
    if (id == null || name == null || bucket.isEmpty) return;
    groups.add(
      DayProjectGroup(
        projectId: id,
        projectName: name,
        entries: List<TimeEntry>.unmodifiable(bucket),
      ),
    );
    bucket = <TimeEntry>[];
  }

  for (final entry in sorted) {
    if (currentId != entry.projectId) {
      flush();
      currentId = entry.projectId;
      currentName = entry.projectName;
    }
    bucket.add(entry);
  }
  flush();
  return groups;
}
