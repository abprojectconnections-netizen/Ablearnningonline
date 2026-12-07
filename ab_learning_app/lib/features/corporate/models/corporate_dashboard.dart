/// The Go `corporate.Dashboard` response (screen 36's KPIs and the
/// reports page). Missing fields read as zero instead of failing.
class CorporateDashboard {
  const CorporateDashboard({
    required this.organizationName,
    required this.employeeCount,
    required this.registeredEmployees,
    required this.trainingBudget,
    required this.activeLearners,
    required this.completionRatePct,
    this.trainingHours = 0,
    this.enrollments = 0,
  });

  final String organizationName;
  final int employeeCount;
  final int registeredEmployees;
  final double trainingBudget;
  final int activeLearners;
  final double completionRatePct;
  final double trainingHours;
  final int enrollments;

  factory CorporateDashboard.fromJson(Map<String, dynamic> json) {
    int whole(String key) => (json[key] as num?)?.toInt() ?? 0;
    double decimal(String key) => (json[key] as num?)?.toDouble() ?? 0;
    final name = json['organization_name'] ?? json['organization'];
    return CorporateDashboard(
      organizationName: name is String ? name : '',
      employeeCount: whole('employee_count'),
      registeredEmployees: whole('registered_employees'),
      trainingBudget: decimal('training_budget'),
      activeLearners: whole('active_learners'),
      completionRatePct: decimal('completion_rate_pct'),
      trainingHours: decimal('training_hours'),
      enrollments: whole('enrollments'),
    );
  }
}
