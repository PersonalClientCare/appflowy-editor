import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/character_shortcut_event_helper.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/delta_input_impl.dart';
import 'package:appflowy_editor/src/editor/util/platform_extension.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

Future<void> onReplace(
  TextEditingDeltaReplacement replacement,
  EditorState editorState,
  List<CharacterShortcutEvent> characterShortcutEvents,
) async {
  AppFlowyEditorLog.input.debug('onReplace: $replacement');

  final selection = editorState.selection;
  if (selection == null) {
    return;
  }

  if (selection.isSingle) {
    // A replacement can be an intermediate IME candidate, including "/".
    if (replacement.composing.isCollapsed &&
        await executeCharacterShortcutEvent(
          editorState,
          replacement.replacementText,
          characterShortcutEvents,
        )) {
      return;
    }

    if (PlatformExtension.isIOS) {
      // remove the trailing '\n' when pressing the return key
      if (replacement.replacementText.endsWith('\n')) {
        replacement = TextEditingDeltaReplacement(
          oldText: replacement.oldText,
          replacementText: replacement.replacementText
              .substring(0, replacement.replacementText.length - 1),
          replacedRange: replacement.replacedRange,
          selection: replacement.selection,
          composing: replacement.composing,
        );
      }
    }

    final node = editorState.getNodesInSelection(selection).first;
    final transaction = editorState.transaction;
    final start = replacement.replacedRange.start;
    final length = replacement.replacedRange.end - start;
    // Try to autocorrect on desktop using the bundled dictionary.
    // Only autocorrect if the word is actually misspelled.
    TextEditingDeltaReplacement replacementToApply = replacement;
    try {
      // A composition in progress (e.g. dead keys or a CJK reading) is not a
      // finished word, so it must not be replaced by a suggestion.
      if ((PlatformExtension.isMacOS ||
              PlatformExtension.isLinux ||
              PlatformExtension.isWindows) &&
          editorState.spellCheckConfiguration != null &&
          replacement.composing.isCollapsed) {
        final replText = replacement.replacementText.trim();
        if (replText.isNotEmpty && !replText.contains(RegExp(r"\s"))) {
          final top = await _topAutocorrection(
            replText,
            editorState.spellCheckConfiguration!,
          );
          if (top != null && top.toLowerCase() != replText.toLowerCase()) {
            replacementToApply = TextEditingDeltaReplacement(
              oldText: replacement.oldText,
              replacementText: top,
              replacedRange: replacement.replacedRange,
              selection: replacement.selection,
              composing: replacement.composing,
            );
          }
        }
      }
    } catch (e) {
      // Fall back silently on any spell-check error.
    }

    final afterSelection = Selection(
      start: Position(
        path: node.path,
        offset: replacement.selection.baseOffset,
      ),
      end: Position(
        path: node.path,
        offset: replacement.selection.extentOffset,
      ),
    );
    transaction
      ..replaceText(
        node,
        start,
        length,
        replacementToApply.replacementText,
        toggledAttributes: editorState.toggledStyle,
      )
      ..afterSelection = afterSelection;
    await editorState.apply(
      transaction,
      options: ApplyOptions(composing: replacement.composing),
    );
  } else {
    await editorState.deleteSelection(
      selection,
      options: ApplyOptions(composing: replacement.composing),
    );
    // insert the replacement
    final insertion = replacement.toInsertion();
    await onInsert(
      insertion,
      editorState,
      characterShortcutEvents,
    );
  }
}

/// Replaces the native spell checker in tests, which cannot load hunspell.
@visibleForTesting
Future<String?> Function(
  String word,
  AppFlowySpellCheckConfiguration config,
)? autocorrectionOverride;

/// The suggestion for a confirmed misspelling of [word], or null.
Future<String?> _topAutocorrection(
  String word,
  AppFlowySpellCheckConfiguration config,
) async {
  final override = autocorrectionOverride;
  if (override != null) {
    return override(word, config);
  }
  await SpellChecker.instance.initialize(config: config);
  // First check if the word is misspelled
  if (SpellChecker.instance.checkWord(word)) {
    return null;
  }
  // Only suggest corrections for confirmed misspellings
  final suggestions = SpellChecker.instance.suggest(word, maxSuggestions: 1);

  return suggestions.isEmpty ? null : suggestions.first;
}

extension on TextEditingDeltaReplacement {
  TextEditingDeltaInsertion toInsertion() {
    final text = oldText.replaceRange(
      replacedRange.start,
      replacedRange.end,
      '',
    );

    return TextEditingDeltaInsertion(
      oldText: text,
      textInserted: replacementText,
      insertionOffset: replacedRange.start,
      selection: selection,
      composing: composing,
    );
  }
}
