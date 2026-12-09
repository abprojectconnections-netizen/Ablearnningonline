import 'package:ab_learning_app/core/di/providers.dart';
import 'package:ab_learning_app/core/network/mock_api_client.dart';
import 'package:ab_learning_app/core/network/rest_exception.dart';
import 'package:ab_learning_app/features/instructor/domain/quiz_draft.dart';
import 'package:ab_learning_app/features/instructor/presentation/instructor_course_builder_screen.dart';
import 'package:ab_learning_app/features/instructor/presentation/quiz_editor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

class _FakeApi extends MockApiClient {
  Map<String, dynamic>? stored;
  Map<String, dynamic>? savedBody;
  Object? saveError;
  Map<String, dynamic> course = {};

  @override
  Future<Map<String, dynamic>?> getInstructorLessonQuiz(int lessonId) async =>
      stored;

  @override
  Future<Map<String, dynamic>> saveInstructorLessonQuiz(
      int lessonId, Map<String, dynamic> body) async {
    final e = saveError;
    if (e != null) throw e;
    savedBody = body;
    return {'id': 1, 'lesson_id': lessonId, ...body};
  }

  @override
  Future<Map<String, dynamic>> getInstructorCourse(int id) async => course;
}

Future<void> _pumpEditor(WidgetTester t, _FakeApi api,
    {bool editable = true}) async {
  useViewport(t, const Size(1280, 1600));
  await t.pumpWidget(ProviderScope(
    overrides: [apiClientProvider.overrideWithValue(api)],
    child: MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => QuizEditorScreen(
                      lessonId: 7,
                      lessonTitle: 'ทดสอบท้ายบท',
                      editable: editable))),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

void main() {
  group('QuizDraft', () {
    test('serialises choices as a, b, c with the picked answer', () {
      final draft = QuizDraft(title: ' Q ', questions: [
        QuestionDraft(
            question: ' 2+2? ', choices: ['3', ' 4 ', '5'], correctIndex: 1),
      ]);
      expect(draft.validate(), isNull);
      expect(draft.toJson(), {
        'title': 'Q',
        'pass_score_pct': 70,
        'questions': [
          {
            'question': '2+2?',
            'choices': [
              {'id': 'a', 'text': '3'},
              {'id': 'b', 'text': '4'},
              {'id': 'c', 'text': '5'},
            ],
            'correct_choice': 'b',
            'skill_tag': '',
          }
        ],
      });
    });

    test('reads the server shape back, answer by id', () {
      final draft = QuizDraft.fromJson({
        'title': 'T',
        'pass_score_pct': 60.0,
        'questions': [
          {
            'question': 'Q',
            'choices': [
              {'id': 'x', 'text': 'one'},
              {'id': 'y', 'text': 'two'},
            ],
            'correct_choice': 'y',
            'skill_tag': 'Go',
          }
        ],
      });
      expect(draft.passScorePct, 60);
      expect(draft.questions.single.choices, ['one', 'two']);
      expect(draft.questions.single.correctIndex, 1);
      expect(draft.questions.single.skillTag, 'Go');
    });

    test('removing a choice keeps the right answer on the same text', () {
      final q = QuestionDraft(choices: ['a', 'b', 'c'], correctIndex: 2);
      q.removeChoice(0);
      expect(q.choices, ['b', 'c']);
      expect(q.correctIndex, 1);
      q.removeChoice(0); // only two left: refused
      expect(q.choices, ['b', 'c']);
      q.addChoice();
      q.removeChoice(1); // removing the answer resets it to the first
      expect(q.correctIndex, 0);
    });

    test('validation names the question and the problem', () {
      expect(QuizDraft(title: '').validate(), 'กรุณาตั้งชื่อแบบทดสอบ');
      expect(QuizDraft(title: 'T', passScorePct: 0).validate(),
          contains('เกณฑ์ผ่าน'));
      expect(QuizDraft(title: 'T', questions: []).validate(),
          contains('อย่างน้อย 1'));
      final draft = QuizDraft(title: 'T', questions: [
        QuestionDraft(question: 'ok', choices: ['1', '2']),
        QuestionDraft(question: 'q2', choices: ['1', ' ']),
      ]);
      expect(draft.validate(), 'ข้อ 2: กรอกตัวเลือกให้ครบ');
    });
  });

  group('QuizEditorScreen', () {
    testWidgets('writes a new quiz and saves the picked answer', (t) async {
      final api = _FakeApi();
      await _pumpEditor(t, api);

      // A new quiz starts with the lesson title and one empty question.
      expect(find.widgetWithText(TextFormField, 'ทดสอบท้ายบท'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextFormField, 'คำถาม'),
          'Go คอมไพล์ด้วยคำสั่งใด');
      await t.enterText(
          find.widgetWithText(TextFormField, 'ตัวเลือก a'), 'go fly');
      await t.enterText(
          find.widgetWithText(TextFormField, 'ตัวเลือก b'), 'go build');
      await t.tap(find.byKey(const ValueKey('quiz-q-0-correct-1')));
      await t.pump();

      await t.tap(find.byKey(const Key('quiz-save')));
      await t.pumpAndSettle();

      final q = (api.savedBody!['questions'] as List).single as Map;
      expect(api.savedBody!['title'], 'ทดสอบท้ายบท');
      expect(q['correct_choice'], 'b');
      expect(
          (q['choices'] as List).map((c) => c['text']), ['go fly', 'go build']);
      // Saved: the editor closes.
      expect(find.byType(QuizEditorScreen), findsNothing);
    });

    testWidgets('an incomplete quiz is not sent', (t) async {
      final api = _FakeApi();
      await _pumpEditor(t, api);
      await t.tap(find.byKey(const Key('quiz-save')));
      await t.pump();
      expect(find.text('ข้อ 1: กรุณาใส่คำถาม'), findsOneWidget);
      expect(api.savedBody, isNull);
    });

    testWidgets('a server refusal is shown and the editor stays open',
        (t) async {
      final api = _FakeApi()
        ..stored = {
          'title': 'เดิม',
          'pass_score_pct': 70,
          'questions': [
            {
              'question': 'Q',
              'choices': [
                {'id': 'a', 'text': '1'},
                {'id': 'b', 'text': '2'},
              ],
              'correct_choice': 'a',
            }
          ],
        }
        ..saveError = const RestException('คอร์สถูกล็อก', statusCode: 409);
      await _pumpEditor(t, api);
      expect(find.widgetWithText(TextFormField, 'เดิม'), findsOneWidget);
      await t.tap(find.byKey(const Key('quiz-save')));
      await t.pumpAndSettle();
      expect(
          find.text('บันทึกแบบทดสอบไม่สำเร็จ: คอร์สถูกล็อก'), findsOneWidget);
      expect(find.byType(QuizEditorScreen), findsOneWidget);
    });

    testWidgets('read-only once the course is under review', (t) async {
      final api = _FakeApi()
        ..stored = {
          'title': 'T',
          'questions': [
            {
              'question': 'Q',
              'choices': [
                {'id': 'a', 'text': '1'},
                {'id': 'b', 'text': '2'},
              ],
              'correct_choice': 'b',
            }
          ],
        };
      await _pumpEditor(t, api, editable: false);
      expect(find.byKey(const Key('quiz-save')), findsNothing);
      expect(find.text('เพิ่มคำถาม'), findsNothing);
      expect(find.textContaining('แก้ไขแบบทดสอบไม่ได้'), findsOneWidget);
    });
  });

  testWidgets('builder lists quiz lessons and holds back an empty one',
      (t) async {
    useViewport(t, const Size(1280, 1200));
    final api = _FakeApi()
      ..course = {
        'id': 3,
        'title': 'คอร์ส',
        'status': 'draft',
        'sections': [
          {
            'id': 1,
            'title': 'บทที่ 1',
            'lessons': [
              {'id': 10, 'title': 'แบบทดสอบ A', 'type': 'quiz'},
              {
                'id': 11,
                'title': 'แบบทดสอบ B',
                'type': 'quiz',
                'question_count': 4,
              },
            ],
          }
        ],
      };
    await t.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child:
          const MaterialApp(home: InstructorCourseBuilderScreen(courseId: 3)),
    ));
    await t.pumpAndSettle();

    expect(find.text('ยังไม่มีคำถาม'), findsOneWidget);
    expect(find.text('4 คำถาม'), findsOneWidget);
    expect(find.text('เพิ่มแบบทดสอบ'), findsOneWidget);
    final submit = t.widget<ButtonStyleButton>(find.ancestor(
        of: find.text('ส่งตรวจสอบ'),
        matching: find.bySubtype<ButtonStyleButton>()));
    expect(submit.onPressed, isNull);

    // Opening a quiz lesson shows its editor.
    await t.tap(find.text('แบบทดสอบ A'));
    await t.pumpAndSettle();
    expect(find.byType(QuizEditorScreen), findsOneWidget);
  });
}
