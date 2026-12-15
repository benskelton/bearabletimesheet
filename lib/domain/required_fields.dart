import 'package:bearabletimesheet/copy.dart';

/// Required fields on the compose card, in on-screen order.
enum RequiredField { project, category, description }

/// The required fields still empty, in on-screen order.
List<RequiredField> missingRequiredFields({
  required String project,
  required String category,
  required String description,
}) => [
  if (project.trim().isEmpty) RequiredField.project,
  if (category.trim().isEmpty) RequiredField.category,
  if (description.trim().isEmpty) RequiredField.description,
];

/// Dry toast naming exactly what is missing, e.g.
/// "Pick a project and a category first."
String missingFieldsMessage(List<RequiredField> missing) {
  final picks = [
    if (missing.contains(RequiredField.project)) Copy.missingProject,
    if (missing.contains(RequiredField.category)) Copy.missingCategory,
  ];
  final needsDescription = missing.contains(RequiredField.description);
  if (picks.isEmpty) {
    return needsDescription ? Copy.missingDescriptionOnly : '';
  }
  final joined = picks.join(' and ');
  return needsDescription
      ? Copy.missingPicksAndDescription(joined)
      : Copy.missingPicks(joined);
}
