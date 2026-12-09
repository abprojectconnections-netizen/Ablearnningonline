import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/providers.dart';
import '../../../core/theme/typography.dart';
import '../domain/quiz_draft.dart';

/// Writes the questions of one quiz lesson. Learners take exactly what is
/// saved here once the course is published; the answers never reach them.
class QuizEditorScreen extends ConsumerStatefulWidget {
  const QuizEditorScreen({
    required this.lessonId,
    required this.lessonTitle,
    this.editable = true,
    super.key,
  });

  final int lessonId;
  final String lessonTitle;
  final bool editable;

  @override
  ConsumerState<QuizEditorScreen> createState() => _QuizEditorScreenState();
}

class _QuizEditorScreenState extends ConsumerState<QuizEditorScreen> {
  QuizDraft? _draft;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  /// Bumped when items are removed so fields re-read the model.
  int _rev = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final json = await ref
          .read(apiClientProvider)
          .getInstructorLessonQuiz(widget.lessonId);
      if (!mounted) return;
      setState(() {
        _draft = json == null
            ? QuizDraft(title: widget.lessonTitle)
            : QuizDraft.fromJson(json);
        _loading = false;
        _rev++;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = 'โหลดแบบทดสอบไม่สำเร็จ: $error';
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final problem = draft.validate();
    if (problem != null) {
      messenger.showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(apiClientProvider)
          .saveInstructorLessonQuiz(widget.lessonId, draft.toJson());
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
          content: Text('บันทึกแบบทดสอบแล้ว (${draft.questions.length} ข้อ)')));
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
            SnackBar(content: Text('บันทึกแบบทดสอบไม่สำเร็จ: $error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _edit(VoidCallback change, {bool rebuildFields = false}) {
    setState(() {
      change();
      if (rebuildFields) _rev++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final readOnly = !widget.editable;
    return Scaffold(
      appBar: AppBar(
        title: Text('แบบทดสอบ: ${widget.lessonTitle}'),
        actions: [
          if (!readOnly && draft != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                key: const Key('quiz-save'),
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined),
                label: const Text('บันทึก'),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null || draft == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_loadError ?? '', textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                          label: const Text('ลองอีกครั้ง')),
                    ]),
                  ),
                )
              : _form(draft, readOnly),
    );
  }

  Widget _form(QuizDraft draft, bool readOnly) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        if (readOnly)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('คอร์สนี้ส่งตรวจหรือเผยแพร่แล้ว แก้ไขแบบทดสอบไม่ได้'),
          ),
        TextFormField(
          key: ValueKey('quiz-title-$_rev'),
          initialValue: draft.title,
          readOnly: readOnly,
          maxLength: 200,
          decoration: const InputDecoration(labelText: 'ชื่อแบบทดสอบ'),
          onChanged: (v) => draft.title = v,
        ),
        TextFormField(
          key: ValueKey('quiz-pass-$_rev'),
          initialValue: '${draft.passScorePct}',
          readOnly: readOnly,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'เกณฑ์ผ่าน (%)', helperText: '1–100'),
          onChanged: (v) => draft.passScorePct = int.tryParse(v.trim()) ?? 0,
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < draft.questions.length; i++)
          _questionCard(draft, i, readOnly),
        if (!readOnly && draft.questions.length < QuizDraft.maxQuestions)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('quiz-add-question'),
              onPressed: () =>
                  _edit(() => draft.questions.add(QuestionDraft())),
              icon: const Icon(Icons.add),
              label: const Text('เพิ่มคำถาม'),
            ),
          ),
      ],
    );
  }

  Widget _questionCard(QuizDraft draft, int i, bool readOnly) {
    final q = draft.questions[i];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('ข้อ ${i + 1}', style: AppTypography.caption)),
            if (!readOnly && draft.questions.length > 1)
              IconButton(
                tooltip: 'ลบคำถาม',
                onPressed: () => _edit(() => draft.questions.removeAt(i),
                    rebuildFields: true),
                icon: const Icon(Icons.delete_outline),
              ),
          ]),
          TextFormField(
            key: ValueKey('quiz-q-$i-$_rev'),
            initialValue: q.question,
            readOnly: readOnly,
            minLines: 1,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'คำถาม'),
            onChanged: (v) => q.question = v,
          ),
          const SizedBox(height: 8),
          const Text('ตัวเลือก (เลือกวงกลมหน้าคำตอบที่ถูก)',
              style: AppTypography.caption),
          RadioGroup<int>(
            groupValue: q.correctIndex,
            onChanged: (v) {
              if (!readOnly && v != null) _edit(() => q.correctIndex = v);
            },
            child: Column(children: [
              for (var j = 0; j < q.choices.length; j++)
                Row(children: [
                  Radio<int>(
                    key: ValueKey('quiz-q-$i-correct-$j'),
                    value: j,
                    enabled: !readOnly,
                  ),
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('quiz-q-$i-c-$j-$_rev'),
                      initialValue: q.choices[j],
                      readOnly: readOnly,
                      decoration: InputDecoration(
                          labelText: 'ตัวเลือก ${QuestionDraft.idFor(j)}'),
                      onChanged: (v) => q.choices[j] = v,
                    ),
                  ),
                  if (!readOnly && q.canRemoveChoice)
                    IconButton(
                      tooltip: 'ลบตัวเลือก',
                      onPressed: () =>
                          _edit(() => q.removeChoice(j), rebuildFields: true),
                      icon: const Icon(Icons.close),
                    ),
                ]),
            ]),
          ),
          if (!readOnly && q.canAddChoice)
            TextButton.icon(
              key: ValueKey('quiz-q-$i-add-choice'),
              onPressed: () => _edit(q.addChoice),
              icon: const Icon(Icons.add),
              label: const Text('เพิ่มตัวเลือก'),
            ),
          TextFormField(
            key: ValueKey('quiz-q-$i-skill-$_rev'),
            initialValue: q.skillTag,
            readOnly: readOnly,
            decoration: const InputDecoration(
                labelText: 'ทักษะที่วัด (ไม่บังคับ)',
                helperText: 'ใช้แสดงผลแยกตามทักษะให้ผู้เรียน'),
            onChanged: (v) => q.skillTag = v,
          ),
        ]),
      ),
    );
  }
}
