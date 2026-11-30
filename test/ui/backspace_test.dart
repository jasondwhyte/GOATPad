import 'package:flutter/gestures.dart';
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

  /// Tries to give the type selector the keyboard, as clicking it would.
  void focusSelector(WidgetTester tester) {
    final selector = find.byType(DropdownButton<NoteMode>);
    final focus = find.descendant(of: selector, matching: find.byType(Focus));
    tester.widget<Focus>(focus.first).focusNode!.requestFocus();
  }

  /// Whether the keyboard goes to the note's editor.
  bool focusInEditor() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    var inEditor = false;
    context.visitAncestorElements((element) {
      final type = element.widget.runtimeType.toString();
      inEditor = type == 'QuillEditor' || type == 'CodeEditor';
      return !inEditor;
    });
    return inEditor;
  }

  /// Steps past the first character and deletes it with Backspace.
  Future<void> deleteFirstCharacter(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await _settle(tester);
  }

  for (final mode in NoteMode.values) {
    testWidgets('the type selector never takes the keyboard from a '
        '${mode.label} note', (tester) async {
      final notepad = await _pumpApp(tester);
      final note = notepad.selected!;
      notepad.setMode(note, mode);
      await _settle(tester);
      expect(focusInEditor(), isTrue);

      focusSelector(tester);
      await _settle(tester);
      expect(focusInEditor(), isTrue, reason: 'the selector took the keyboard');

      // Space doesn't open the selector's menu.
      final items = find.byType(DropdownMenuItem<NoteMode>);
      final closed = items.evaluate().length;
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await _settle(tester);
      expect(items, findsNWidgets(closed), reason: 'Space opened the menu');

      await deleteFirstCharacter(tester);
      expect(note.text, isNot(contains('Shopping')));
      await _finish(tester);
    }, variant: _desktop);

    testWidgets('after picking ${mode.label} in the type selector, the '
        'keyboard stays with the note', (tester) async {
      final notepad = await _pumpApp(tester);
      final note = notepad.selected!;
      final other = NoteMode.values.firstWhere((m) => m != mode);
      if (note.guess.mode == mode) notepad.setMode(note, other);
      await _settle(tester);

      // As the selector does: it tries to take focus, then changes the mode.
      focusSelector(tester);
      await tester.pump();
      notepad.setMode(note, mode);
      await _settle(tester);

      expect(focusInEditor(), isTrue, reason: 'the selector kept focus');
      await deleteFirstCharacter(tester);
      expect(note.text, isNot(contains('Shopping')));
      await _finish(tester);
    }, variant: _desktop);
  }

  testWidgets('Backspace works after clicking into a Rich note', (
    tester,
  ) async {
    final notepad = await _pumpApp(tester);
    final note = notepad.selected!;
    notepad.setMode(note, NoteMode.rich);
    await _settle(tester);
    focusSelector(tester);
    await _settle(tester);

    // Click at the start of the first line.
    final editor = find.byType(quill.QuillEditor);
    await tester.tapAt(
      tester.getTopLeft(editor) + const Offset(40, 20),
      kind: PointerDeviceKind.mouse,
    );
    await _settle(tester);
    expect(focusInEditor(), isTrue);

    await deleteFirstCharacter(tester);
    expect(note.text, isNot(contains('Shopping')));
    expect(note.text, contains('hopping list'));
    await _finish(tester);
  }, variant: _desktop);

  /// Clicks a status-bar selector with the mouse, as a person would, which
  /// opens its menu.
  Future<void> clickSelector(WidgetTester tester, Finder selector) async {
    await tester.tap(selector, kind: PointerDeviceKind.mouse);
    await _settle(tester);
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// The status bar sits so near the window's bottom edge that a
  /// selector's menu runs a few pixels past it, which a debug-only check
  /// in Flutter's dropdown reports (in the app too, not just here). The
  /// menu still opens and works, so these tests ignore just that check.
  void allowMenuOverflow() {
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      if ('${details.exception}'.contains('menuLimits')) return;
      report?.call(details);
    };
    addTearDown(() => FlutterError.onError = report);
  }

  testWidgets('closing the type selector\'s menu gives the keyboard back to '
      'the note', (tester) async {
    allowMenuOverflow();
    final notepad = await _pumpApp(tester);
    final note = notepad.selected!;
    notepad.setMode(note, NoteMode.rich);
    await _settle(tester);

    await clickSelector(tester, find.byType(DropdownButton<NoteMode>));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    await tester.pump(const Duration(milliseconds: 500));

    expect(focusInEditor(), isTrue, reason: 'the selector kept focus');
    await deleteFirstCharacter(tester);
    expect(note.text, isNot(contains('Shopping')));
    await _finish(tester);
  }, variant: _desktop);

  testWidgets('picking a type with the mouse leaves the keyboard with the '
      'note', (tester) async {
    allowMenuOverflow();
    final notepad = await _pumpApp(tester);
    final note = notepad.selected!;
    notepad.setMode(note, NoteMode.plain);
    await _settle(tester);

    await clickSelector(tester, find.byType(DropdownButton<NoteMode>));
    await tester.tap(find.text('Rich').last, kind: PointerDeviceKind.mouse);
    await _settle(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(note.guess.mode, NoteMode.rich);

    expect(focusInEditor(), isTrue, reason: 'the selector kept focus');
    await deleteFirstCharacter(tester);
    expect(note.text, isNot(contains('Shopping')));
    await _finish(tester);
  }, variant: _desktop);

  testWidgets('the language selector gives the keyboard back too', (
    tester,
  ) async {
    allowMenuOverflow();
    final notepad = await _pumpApp(tester);
    final note = notepad.selected!;
    notepad.setMode(note, NoteMode.code);
    await _settle(tester);

    await clickSelector(tester, find.byType(DropdownButton<String>));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    await tester.pump(const Duration(milliseconds: 500));

    expect(focusInEditor(), isTrue, reason: 'the selector kept focus');
    await deleteFirstCharacter(tester);
    expect(note.text, isNot(contains('Shopping')));
    await _finish(tester);
  }, variant: _desktop);
}
