/// Editable quiz for one quiz lesson, mirroring the API body of
/// `PUT /instructor/lessons/{id}/quiz`. Kept free of Flutter so the rules
/// can be unit-tested; the server checks the same rules again.
class QuizDraft {
  QuizDraft({
    this.title = '',
    this.passScorePct = 70,
    List<QuestionDraft>? questions,
  }) : questions = questions ?? [QuestionDraft()];

  factory QuizDraft.fromJson(Map<String, dynamic> json) => QuizDraft(
        title: json['title'] as String? ?? '',
        passScorePct: (json['pass_score_pct'] as num?)?.round() ?? 70,
        questions: (json['questions'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()
            .map(QuestionDraft.fromJson)
            .toList(),
      );

  static const maxQuestions = 50;

  String title;
  int passScorePct;
  final List<QuestionDraft> questions;

  /// The first problem in Thai, or `null` when the quiz can be saved.
  String? validate() {
    if (title.trim().isEmpty) return 'กรุณาตั้งชื่อแบบทดสอบ';
    if (title.trim().runes.length > 200) {
      return 'ชื่อแบบทดสอบยาวเกิน 200 ตัวอักษร';
    }
    if (passScorePct < 1 || passScorePct > 100) {
      return 'เกณฑ์ผ่านต้องอยู่ระหว่าง 1–100%';
    }
    if (questions.isEmpty) return 'เพิ่มคำถามอย่างน้อย 1 ข้อ';
    if (questions.length > maxQuestions) {
      return 'คำถามได้ไม่เกิน $maxQuestions ข้อ';
    }
    for (var i = 0; i < questions.length; i++) {
      final problem = questions[i].validate();
      if (problem != null) return 'ข้อ ${i + 1}: $problem';
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'title': title.trim(),
        'pass_score_pct': passScorePct,
        'questions': [for (final q in questions) q.toJson()],
      };
}

class QuestionDraft {
  QuestionDraft({
    this.question = '',
    List<String>? choices,
    this.correctIndex = 0,
    this.skillTag = '',
  }) : choices = choices ?? ['', ''];

  /// Choice ids from the server are mapped to positions; ids are
  /// regenerated as a, b, c… on save, so the order is what matters.
  factory QuestionDraft.fromJson(Map<String, dynamic> json) {
    final raw = (json['choices'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final correct = json['correct_choice'] as String?;
    final index = raw.indexWhere((c) => c['id'] == correct);
    return QuestionDraft(
      question: json['question'] as String? ?? '',
      choices: [for (final c in raw) c['text'] as String? ?? ''],
      correctIndex: index < 0 ? 0 : index,
      skillTag: json['skill_tag'] as String? ?? '',
    );
  }

  static const minChoices = 2;
  static const maxChoices = 6;

  String question;
  final List<String> choices;
  int correctIndex;
  String skillTag;

  bool get canAddChoice => choices.length < maxChoices;
  bool get canRemoveChoice => choices.length > minChoices;

  void addChoice() {
    if (canAddChoice) choices.add('');
  }

  void removeChoice(int index) {
    if (!canRemoveChoice) return;
    choices.removeAt(index);
    if (correctIndex == index) {
      correctIndex = 0;
    } else if (correctIndex > index) {
      correctIndex--;
    }
  }

  String? validate() {
    if (question.trim().isEmpty) return 'กรุณาใส่คำถาม';
    if (question.trim().runes.length > 2000) {
      return 'คำถามยาวเกิน 2000 ตัวอักษร';
    }
    if (choices.length < minChoices || choices.length > maxChoices) {
      return 'ต้องมีตัวเลือก $minChoices–$maxChoices ข้อ';
    }
    if (choices.any((c) => c.trim().isEmpty)) return 'กรอกตัวเลือกให้ครบ';
    if (choices.any((c) => c.trim().runes.length > 500)) {
      return 'ตัวเลือกยาวเกิน 500 ตัวอักษร';
    }
    if (correctIndex < 0 || correctIndex >= choices.length) {
      return 'เลือกคำตอบที่ถูกต้อง';
    }
    if (skillTag.trim().runes.length > 100) {
      return 'ชื่อทักษะยาวเกิน 100 ตัวอักษร';
    }
    return null;
  }

  static String idFor(int index) => String.fromCharCode(97 + index);

  Map<String, dynamic> toJson() => {
        'question': question.trim(),
        'choices': [
          for (var i = 0; i < choices.length; i++)
            {'id': idFor(i), 'text': choices[i].trim()},
        ],
        'correct_choice': idFor(correctIndex),
        'skill_tag': skillTag.trim(),
      };
}
