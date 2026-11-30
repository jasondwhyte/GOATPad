import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:goatpad/src/app.dart';
import 'package:goatpad/src/notepad/notepad.dart';
import 'package:goatpad/src/notes/note_mode.dart';
import 'package:goatpad/src/store/note_store.dart';

/// GPad is a desktop app; flutter_test pretends to be Android otherwise.
final _desktop = TargetPlatformVariant({
  TargetPlatform.linux,
  TargetPlatform.windows,
});

/// Starts GPad on a fresh in-memory store with one pasted note selected.
Future<Notepad> _pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final notepad = Notepad.load(NoteStore.inMemory());
  notepad.pasteAsNewNote('Shopping list\napples\npears');
  await tester.pumpWidget(GPadApp(notepad: notepad));
  await _settle(tester);
  return notepad;
}

/// Lets the editor lay out and take focus, which it does a frame later.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Drops keyboard focus so the editors' cursors stop blinking, leaving no
/// timers running when the test ends.
Future<void> _finish(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final mode in NoteMode.values) {
    testWidgets('Backspace deletes a character in a ${mode.label} note', (
      tester,
    ) async {
      final notepad = await _pumpApp(tester);
      final note = notepad.selected!;
      notepad.setMode(note, mode);
      await _settle(tester);
      expect(note.guess.mode, mode);
      expect(note.text, contains('Shopping list'));

      // The cursor starts at the very beginning; step past the "S".
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await _settle(tester);

      expect(note.text, isNot(contains('Shopping')));
      expect(note.text, contains('hopping list'));
      await _finish(tester);
    }, variant: _desktop);
  }

  /// Focuses the type selector, as clicking it does before its menu opens.
  void focusSelector(WidgetTester tester) {
    final selector = find.byType(DropdownButton<NoteMode>);
    final focus = find.descendant(of: selector, matching: find.byType(Focus));
    Focus.of(tester.element(focus.first)).requestFocus();
  }

  /// Whether keyboard focus is in the note's editor.
  bool focusInEditor() {
    final context = FocusManager.instance.primaryFocus?.context;
    debugPrint(
      'Primary focus: ${FocusManager.instance.primaryFocus} '
      '(${context?.widget.runtimeType})',
    );
    if (context == null) return false;
    var inEditor = false;
    context.visitAncestorElements((element) {
      final type = element.widget.runtimeType.toString();
      inEditor = type == 'QuillEditor' || type == 'CodeEditor';
      return !inEditor;
    });
    return inEditor;
  }

  for (final mode in NoteMode.values) {
    testWidgets('after picking ${mode.label} in the type selector, keys go '
        'to the note', (tester) async {
      final notepad = await _pumpApp(tester);
      final note = notepad.selected!;
      final other = NoteMode.values.firstWhere((m) => m != mode);
      if (note.guess.mode == mode) notepad.setMode(note, other);
      await _settle(tester);

      focusSelector(tester);
      await tester.pump();
      notepad.setMode(note, mode);
      await _settle(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(focusInEditor(), isTrue, reason: 'the selector kept focus');
      await _finish(tester);
    }, variant: _desktop);

    testWidgets('clicking into a ${mode.label} note takes focus from the '
        'type selector', (tester) async {
      final notepad = await _pumpApp(tester);
      final note = notepad.selected!;
      notepad.setMode(note, mode);
      await _settle(tester);

      focusSelector(tester);
      await tester.pump();
      expect(focusInEditor(), isFalse);

      await tester.tap(
        find.byWidgetPredicate(
          (widget) => const {
            'QuillEditor',
            'CodeEditor',
          }.contains(widget.runtimeType.toString()),
        ),
      );
      await _settle(tester);
      expect(focusInEditor(), isTrue, reason: 'the click left focus elsewhere');

      if (mode == NoteMode.rich) {
        debugPrint(
          'Selection after click: ${tester.widget<quill.QuillEditor>(find.byType(quill.QuillEditor)).controller.selection}',
        );
      }
      final before = note.text;
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await _settle(tester);
      expect(note.text.length, before.length - 1);
      await _finish(tester);
    }, variant: _desktop);
  }

  testWidgets('a click into a Rich note, then Backspace', (tester) async {
    final notepad = await _pumpApp(tester);
    final note = notepad.selected!;
    notepad.setMode(note, NoteMode.rich);
    await _settle(tester);
    final editor = find.byType(quill.QuillEditor);
    final controller = tester.widget<quill.QuillEditor>(editor).controller;
    debugPrint(
      'Before click: ${controller.selection} '
      'length ${controller.document.length}',
    );

    await tester.tapAt(tester.getTopLeft(editor) + const Offset(60, 30));
    await _settle(tester);
    debugPrint('After click: ${controller.selection} focus ${focusInEditor()}');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _settle(tester);
    debugPrint('After arrow: ${controller.selection}');
    final before = note.text;
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await _settle(tester);
    debugPrint(
      'After Backspace: ${controller.selection} '
      'text ${note.text.length} was ${before.length}',
    );
    expect(note.text.length, before.length - 1);
    await _finish(tester);
  }, variant: _desktop);
}
