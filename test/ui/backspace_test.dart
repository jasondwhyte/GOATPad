import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  for (final mode in NoteMode.values) {
    testWidgets('after picking ${mode.label} in the mode menu, keys reach '
        'the editor', (tester) async {
      final notepad = await _pumpApp(tester);
      final note = notepad.selected!;
      final other = NoteMode.values.firstWhere((m) => m != note.guess.mode);
      // Start from another mode, so picking [mode] changes it.
      if (note.guess.mode == mode) notepad.setMode(note, other);
      await _settle(tester);

      await tester.tap(find.byType(DropdownButton<NoteMode>));
      await _settle(tester);
      await tester.tap(find.text(mode.label).last);
      await _settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(note.guess.mode, mode);

      final focus = FocusManager.instance.primaryFocus;
      debugPrint(
        'Focus after picking ${mode.label}: $focus '
        '(context: ${focus?.context?.widget.runtimeType})',
      );
      expect(
        find.ancestor(
          of: find.byWidget(focus!.context!.widget),
          matching: find.byType(DropdownButton<NoteMode>),
        ),
        findsNothing,
        reason: 'the mode menu kept keyboard focus',
      );

      final before = note.text;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await _settle(tester);
      expect(note.text.length, before.length - 1);

      // Space must not open the mode menu.
      final items = find.byType(DropdownMenuItem<NoteMode>);
      final closed = items.evaluate().length;
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await _settle(tester);
      expect(items, findsNWidgets(closed), reason: 'Space opened the menu');
      await _finish(tester);
    }, variant: _desktop);
  }
}
