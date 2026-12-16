import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/scroll/auto_scroller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Regression test for f-20261216-6d6y: the editor is removed while an
  // auto-scroll is still stepping. The position update scheduled by the scroll
  // must not touch the notifiers of the disposed list.
  testWidgets(
    'an editor removed during an auto-scroll does not update its disposed notifiers',
    (tester) async {
      final editorState = EditorState(
        document: Document(
          root: pageNode(
            children: List.generate(
              80,
              (index) => paragraphNode(text: 'line $index'),
            ),
          ),
        ),
      );
      addTearDown(editorState.dispose);
      final showEditor = ValueNotifier<bool>(true);
      addTearDown(showEditor.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: showEditor,
              builder: (context, show, _) => show
                  ? AppFlowyEditor(editorState: editorState)
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      final scroller = AutoScroller(
        scrollable,
        // remove the editor right after the first scroll step
        onScrollViewScrolled: () => showEditor.value = false,
      );
      scroller.startAutoScroll(
        const Offset(100, 500),
        direction: AxisDirection.down,
      );

      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(find.byType(AppFlowyEditor), findsNothing);
      expect(tester.takeException(), isNull);
      scroller.stopAutoScroll();
    },
  );
}
