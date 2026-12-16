import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/delta_input_on_replace_impl.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late EditorState state;

  setUp(() {
    state = EditorState(
      document: Document(
        root: pageNode(children: [paragraphNode(text: 'Hallo')]),
      ),
    )
      ..selection = Selection.collapsed(Position(path: [0], offset: 5))
      ..spellCheckConfiguration = const HunspellSpellCheckOptions(
        affPath: 'unused.aff',
        dicPath: 'unused.dic',
      );
    addTearDown(state.dispose);
    // every word counts as misspelled and is corrected to "Hallo"
    autocorrectionOverride = (word, config) async => 'Hallo';
    addTearDown(() => autocorrectionOverride = null);
  });

  String text() => state.document.first!.delta!.toPlainText();

  TextEditingDeltaReplacement replace(
    String replacementText,
    TextRange composing,
  ) {
    return TextEditingDeltaReplacement(
      oldText: 'Hallo',
      replacementText: replacementText,
      replacedRange: const TextRange(start: 0, end: 5),
      selection: TextSelection.collapsed(offset: replacementText.length),
      composing: composing,
    );
  }

  testWidgets('a word that is not being composed is autocorrected',
      (tester) async {
    await onReplace(replace('Hallox', TextRange.empty), state, const []);
    await tester.pump(state.minHistoryItemDuration);
    expect(text(), 'Hallo');
  });

  testWidgets('a replacement that is still being composed is applied verbatim',
      (tester) async {
    await onReplace(
      replace('kmmm', const TextRange(start: 0, end: 4)),
      state,
      const [],
    );
    await tester.pump(state.minHistoryItemDuration);
    expect(text(), 'kmmm');
  });
}
