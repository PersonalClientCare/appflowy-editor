import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infra/testable_editor.dart';
import '../../../util/util.dart';

/// The gap the menu keeps between the caret and its top or bottom edge.
const _menuGap = 10.0;

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('slash menu away from the window origin', () {
    testWidgets('opens directly under the caret inside a dialog',
        (tester) async {
      final editorState = await _pumpEditor(
        tester,
        host: (editor) => _DialogHost(editor: editor),
      );
      await _openSlashMenu(tester, editorState);

      final caret = _caretInGlobal(editorState);
      final origin = _overlayOrigin(tester);
      final menu = _menuPositioned(tester);

      expect(menu.top, closeTo(caret.bottom + _menuGap - origin.dy, 0.5));
      expect(menu.left, closeTo(caret.right - origin.dx, 0.5));
      expect(menu.bottom, isNull);
      await _closeMenu(tester);
    });

    testWidgets('opens above the caret when the window has no room below',
        (tester) async {
      final editorState = await _pumpEditor(
        tester,
        host: (editor) => _PositionedHost(
          top: 470,
          left: 300,
          width: 420,
          height: 100,
          editor: editor,
        ),
      );
      await _openSlashMenu(tester, editorState);

      final caret = _caretInGlobal(editorState);
      final origin = _overlayOrigin(tester);
      final overlayHeight = tester.getSize(_rootOverlay).height;
      final menu = _menuPositioned(tester);

      expect(menu.top, isNull);
      expect(
        menu.bottom,
        closeTo(overlayHeight - (caret.top - _menuGap - origin.dy), 0.5),
      );
      expect(menu.left, closeTo(caret.right - origin.dx, 0.5));
      await _closeMenu(tester);
    });

    testWidgets('keeps the menu under the caret at the window origin',
        (tester) async {
      final editorState = await _pumpEditor(
        tester,
        host: (editor) => editor,
      );
      await _openSlashMenu(tester, editorState);

      final caret = _caretInGlobal(editorState);
      final menu = _menuPositioned(tester);

      expect(menu.top, closeTo(caret.bottom + _menuGap, 0.5));
      expect(menu.left, closeTo(caret.right, 0.5));
      expect(menu.bottom, isNull);
      await _closeMenu(tester);
    });

    testWidgets('customSlashCommand menuHeight decides above or below',
        (tester) async {
      final editorState = await _pumpEditor(
        tester,
        shortcut: customSlashCommand(
          singleColumnVisibleMenuItems,
          menuHeight: 56,
        ),
        host: (editor) => _PositionedHost(
          top: 470,
          left: 300,
          width: 420,
          height: 100,
          editor: editor,
        ),
      );
      await _openSlashMenu(tester, editorState);

      final caret = _caretInGlobal(editorState);
      final origin = _overlayOrigin(tester);
      final menu = _menuPositioned(tester);

      // A 56px menu fits under the caret, so it opens below rather than above.
      expect(menu.top, closeTo(caret.bottom + _menuGap - origin.dy, 0.5));
      expect(menu.bottom, isNull);
      await _closeMenu(tester);
    });

    testWidgets('typing works again after the menu closes', (tester) async {
      final editorState = await _pumpEditor(
        tester,
        host: (editor) => editor,
      );
      await _openSlashMenu(tester, editorState);
      await _closeMenu(tester);

      await MockIMEInput(editorState: editorState, tester: tester)
          .typeText('a');
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        editorState.getNodeAtPath([0])!.delta!.toPlainText(),
        contains('a'),
      );
    });

    testWidgets('closing the dialog with the slash menu open does not throw',
        (tester) async {
      final editorState = await _pumpEditor(
        tester,
        host: (editor) => _DialogHost(editor: editor),
      );
      await _openSlashMenu(tester, editorState);
      expect(find.byType(SelectionMenuWidget), findsOneWidget);

      Navigator.of(tester.element(find.byType(Dialog))).pop();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(SelectionMenuWidget), findsNothing);
    });

    testWidgets(
        'removing the editor with the slash menu open does not throw and '
        'the menu goes away', (tester) async {
      final showEditor = ValueNotifier<bool>(true);
      addTearDown(showEditor.dispose);
      final editorState = await _pumpEditor(
        tester,
        host: (editor) => ValueListenableBuilder<bool>(
          valueListenable: showEditor,
          builder: (_, show, __) => show
              ? _PositionedHost(
                  top: 200,
                  left: 200,
                  width: 420,
                  height: 160,
                  editor: editor,
                )
              : const SizedBox.shrink(),
        ),
      );
      await _openSlashMenu(tester, editorState);
      expect(find.byType(SelectionMenuWidget), findsOneWidget);

      showEditor.value = false;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(SelectionMenuWidget), findsNothing);

      editorState.dispose();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    });
  });
}

final _rootOverlay = find.byType(Overlay).first;

Future<EditorState> _pumpEditor(
  WidgetTester tester, {
  required Widget Function(Widget editor) host,
  CharacterShortcutEvent? shortcut,
}) async {
  await AppFlowyEditorLocalizations.load(const Locale('en'));
  final editorState = EditorState(document: Document.blank());
  editorState.document.addParagraphs(
    3,
    initialText: 'Welcome to AppFlowy',
  );
  final editor = AppFlowyEditor(
    editorState: editorState,
    characterShortcutEvents: [shortcut ?? slashCommand],
    editorStyle: EditorStyle.desktop(),
  );

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        AppFlowyEditorLocalizations.delegate,
      ],
      supportedLocales: AppFlowyEditorLocalizations.delegate.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(body: host(editor)),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
  return editorState;
}

/// Escape closes the menu, so the host can be torn down afterwards.
Future<void> _closeMenu(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pump(const Duration(milliseconds: 500));
  expect(find.byType(SelectionMenuWidget), findsNothing);
}

/// Puts the caret at the start of the first paragraph and types "/".
Future<void> _openSlashMenu(
  WidgetTester tester,
  EditorState editorState,
) async {
  unawaited(
    editorState.updateSelectionWithReason(
      Selection.collapsed(Position(path: [0])),
      reason: SelectionUpdateReason.uiEvent,
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
  await MockIMEInput(editorState: editorState, tester: tester).typeText('/');
  await tester.pump(const Duration(milliseconds: 500));
  expect(find.byType(SelectionMenuWidget), findsOneWidget);
}

/// The caret of the selection's end in global coordinates, measured from the
/// render box of the node that holds it.
Rect _caretInGlobal(EditorState editorState) {
  final position = editorState.selection!.end;
  final selectable = editorState.getNodeAtPath(position.path)!.selectable!;
  final cursor = selectable.getCursorRectInPosition(
    position,
    shiftWithBaseOffset: true,
  )!;
  final box = (selectable as State).context.findRenderObject()! as RenderBox;

  return box.localToGlobal(cursor.topLeft) & cursor.size;
}

Offset _overlayOrigin(WidgetTester tester) {
  return tester.getTopLeft(_rootOverlay);
}

/// The Positioned that places the menu in the root overlay.
Positioned _menuPositioned(WidgetTester tester) {
  return tester.widget<Positioned>(
    find
        .ancestor(
          of: find.byType(SelectionMenuWidget),
          matching: find.byType(Positioned),
        )
        .first,
  );
}

/// Opens the editor in a dialog after the first frame, as the app does.
class _DialogHost extends StatefulWidget {
  const _DialogHost({required this.editor});

  final Widget editor;

  @override
  State<_DialogHost> createState() => _DialogHostState();
}

class _DialogHostState extends State<_DialogHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          child: SizedBox(width: 420, height: 160, child: widget.editor),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _PositionedHost extends StatelessWidget {
  const _PositionedHost({
    required this.top,
    required this.left,
    required this.width,
    required this.height,
    required this.editor,
  });

  final double top;
  final double left;
  final double width;
  final double height;
  final Widget editor;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: top,
          left: left,
          width: width,
          height: height,
          child: editor,
        ),
      ],
    );
  }
}
