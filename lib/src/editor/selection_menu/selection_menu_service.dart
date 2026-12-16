import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';

abstract class SelectionMenuService {
  Offset get offset;

  Alignment get alignment;

  SelectionMenuStyle get style;

  Future<void> show();

  void dismiss();

  (double? left, double? top, double? right, double? bottom) getPosition();
}

class SelectionMenu extends SelectionMenuService {
  SelectionMenu({
    required this.context,
    required this.editorState,
    required this.selectionMenuItems,
    this.deleteSlashByDefault = true,
    this.deleteKeywordsByDefault = false,
    this.style = SelectionMenuStyle.light,
    this.itemCountFilter = 0,
    this.singleColumn = false,
    this.menuHeight = 300,
    this.menuWidth = 300,
  });

  final BuildContext context;
  final EditorState editorState;
  final List<SelectionMenuItem> selectionMenuItems;
  final bool deleteSlashByDefault;
  final bool deleteKeywordsByDefault;
  final bool singleColumn;
  final double menuHeight;
  final double menuWidth;

  @override
  final SelectionMenuStyle style;

  OverlayEntry? _selectionMenuEntry;
  VoidCallback? _detachInput;
  Offset _offset = Offset.zero;
  Alignment _alignment = Alignment.topLeft;
  int itemCountFilter;

  // The service's selection at show time. It turns null when its widget is
  // disposed, which is how a closing host is noticed.
  ValueNotifier<Selection?>? _serviceSelection;

  @override
  void dismiss() {
    // The overlay can remain mounted until the next frame. The next key
    // must already be routed to the editor once the menu is dismissed.
    _detachInput?.call();
    _detachInput = null;
    final entry = _selectionMenuEntry;
    _selectionMenuEntry = null;
    _stopListening();

    if (entry != null && !editorState.isDisposed) {
      editorState.service.keyboardService?.enable();
      editorState.service.scrollService?.enable();
    }
    entry?.remove();

    // workaround: SelectionService has been released after hot reload.
    final isEditorLive = !editorState.isDisposed &&
        editorState.service.selectionServiceKey.currentState != null;
    if (isEditorLive) {
      // focus to reload the selection after the menu dismissed.
      editorState.selection = editorState.selection;
    }
  }

  /// Dismisses once the frame is done. Used when the host is being torn down:
  /// the overlay must not change mid-build, and the editor's services are gone.
  void _dismissAfterFrame() {
    final entry = _selectionMenuEntry;
    _stopListening();
    if (entry == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_selectionMenuEntry == entry) {
        dismiss();
      }
    });
  }

  void _stopListening() {
    editorState.onDispose.removeListener(_onEditorDispose);
    editorState.service.selectionServiceDisposals.removeListener(
      _onSelectionServiceDisposed,
    );
    _serviceSelection?.removeListener(_onSelectionChange);
    _serviceSelection = null;
  }

  RenderBox? get _overlayBox =>
      Overlay.of(context, rootOverlay: true).context.findRenderObject()
          as RenderBox?;

  @override
  Future<void> show() async {
    // The IME may send the first query before the overlay is built.
    final queryStart = editorState.selection?.end;
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      _show(queryStart);
      completer.complete();
    });

    return completer.future;
  }

  void _show(Position? queryStart) {
    dismiss();

    final selectionService = editorState.service.selectionService;
    final selectionRects = selectionService.selectionRects;
    final overlayBox = _overlayBox;
    if (selectionRects.isEmpty || overlayBox == null) {
      return;
    }

    calculateSelectionMenuOffset(selectionRects.first);
    final (left, top, right, bottom) = getPosition();

    // The tap-away area covers the overlay the menu is positioned in.
    _selectionMenuEntry = OverlayEntry(
      builder: (context) {
        return SizedBox.expand(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    dismiss();
                  },
                ),
              ),
              Positioned(
                top: top,
                bottom: bottom,
                left: left,
                right: right,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SelectionMenuWidget(
                    selectionMenuStyle: style,
                    singleColumn: singleColumn,
                    items: selectionMenuItems
                      ..forEach((element) {
                        element.deleteSlash = deleteSlashByDefault;
                        element.deleteKeywords = deleteKeywordsByDefault;
                        element.onSelected = () {
                          dismiss();
                        };
                      }),
                    maxItemInRow: 5,
                    editorState: editorState,
                    itemCountFilter: itemCountFilter,
                    menuService: this,
                    queryStart: queryStart,
                    onExit: dismiss,
                    onInputAttached: (detach) => _detachInput = detach,
                    deleteSlashByDefault: deleteSlashByDefault,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    Overlay.of(context, rootOverlay: true).insert(_selectionMenuEntry!);

    editorState.service.keyboardService?.enable();
    editorState.service.scrollService?.disable();
    editorState.onDispose.addListener(_onEditorDispose);
    // The service's selection is UI-only: typing moves the editor selection
    // without touching it, so the menu stays open while its query is edited.
    _serviceSelection = selectionService.currentSelection;
    _serviceSelection!.addListener(_onSelectionChange);
    editorState.service.selectionServiceDisposals
        .addListener(_onSelectionServiceDisposed);
  }

  @override
  Alignment get alignment {
    return _alignment;
  }

  @override
  Offset get offset {
    return _offset;
  }

  void _onSelectionChange() {
    final keyboardService = editorState.service.keyboardService;
    if (keyboardService is KeyboardServiceWidgetState &&
        keyboardService.textInputService.isApplyingSelectionMenuInput) {
      return;
    }

    if (_serviceSelection?.value == null) {
      return;
    }

    dismiss();
  }

  void _onSelectionServiceDisposed() {
    _dismissAfterFrame();
  }

  void _onEditorDispose() {
    _dismissAfterFrame();
  }

  @override
  (double? left, double? top, double? right, double? bottom) getPosition() {
    double? left, top, right, bottom;
    switch (alignment) {
      case Alignment.topLeft:
        left = offset.dx;
        top = offset.dy;
        break;

      case Alignment.bottomLeft:
        left = offset.dx;
        bottom = offset.dy;
        break;

      case Alignment.topRight:
        right = offset.dx;
        top = offset.dy;
        break;

      case Alignment.bottomRight:
        right = offset.dx;
        bottom = offset.dy;
        break;
    }

    return (left, top, right, bottom);
  }

  void calculateSelectionMenuOffset(Rect rect) {
    final overlayBox = _overlayBox;
    if (overlayBox == null) {
      return;
    }

    // Workaround: We can customize the padding through the [EditorStyle],
    // but the coordinates of overlay are not properly converted currently.
    // Just subtract the padding here as a result.
    const menuOffset = Offset(0, 10);
    // The rect is global, but the menu is positioned in the overlay's space,
    // which is not the window origin when the editor sits in a dialog.
    final overlaySize = overlayBox.size;

    // show below default
    _alignment = Alignment.topLeft;
    var offset = overlayBox.globalToLocal(rect.bottomRight) + menuOffset;
    _offset = offset;

    // show above
    if (offset.dy + menuHeight >= overlaySize.height) {
      offset = overlayBox.globalToLocal(rect.topRight) - menuOffset;
      _alignment = Alignment.bottomLeft;

      _offset = Offset(
        offset.dx,
        overlaySize.height - offset.dy,
      );
    }

    // show on right
    if (_offset.dx + menuWidth < overlaySize.width) {
      _offset = Offset(
        _offset.dx,
        _offset.dy,
      );
    } else if (offset.dx > menuWidth) {
      // show on left
      _alignment = _alignment == Alignment.topLeft
          ? Alignment.topRight
          : Alignment.bottomRight;

      _offset = Offset(
        overlaySize.width - _offset.dx,
        _offset.dy,
      );
    }

    // Neither side fits: keep a left-anchored menu inside the overlay.
    if (_alignment == Alignment.topLeft || _alignment == Alignment.bottomLeft) {
      final maxLeft =
          (overlaySize.width - menuWidth).clamp(0.0, double.infinity);
      _offset = Offset(_offset.dx.clamp(0.0, maxLeft).toDouble(), _offset.dy);
    }
  }
}

final List<SelectionMenuItem> standardSelectionMenuItems = [
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.text,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'text',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['text'],
    handler: (editorState, _, __) async {
      await insertNodeAfterSelection(editorState, paragraphNode());
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.heading1,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'h1',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['heading 1, h1'],
    handler: (editorState, _, __) async {
      await insertHeadingAfterSelection(editorState, 1);
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.heading2,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'h2',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['heading 2, h2'],
    handler: (editorState, _, __) async {
      await insertHeadingAfterSelection(editorState, 2);
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.heading3,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'h3',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['heading 3, h3'],
    handler: (editorState, _, __) async {
      await insertHeadingAfterSelection(editorState, 3);
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.image,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'image',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['image'],
    handler: (editorState, menuService, context) async {
      final container = Overlay.of(context, rootOverlay: true);
      showImageMenu(container, editorState, menuService);
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.bulletedList,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'bulleted_list',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['bulleted list', 'list', 'unordered list'],
    handler: (editorState, _, __) async {
      await insertBulletedListAfterSelection(editorState);
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.numberedList,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'number',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['numbered list', 'list', 'ordered list'],
    handler: (editorState, _, __) async {
      await insertNumberedListAfterSelection(editorState);
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.checkbox,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'checkbox',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['todo list', 'list', 'checkbox list'],
    handler: (editorState, _, __) async {
      await insertCheckboxAfterSelection(editorState);
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.quote,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'quote',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['quote', 'refer'],
    handler: (editorState, _, __) async {
      await insertQuoteAfterSelection(editorState);
    },
  ),
  dividerMenuItem,
  tableMenuItem,
];

final List<SelectionMenuItem> singleColumnVisibleMenuItems = [
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.text,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'text',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['text'],
    handler: (editorState, _, __) async {
      await insertNodeAfterSelection(editorState, paragraphNode());
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.heading1,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'h1',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['heading 1, h1'],
    handler: (editorState, _, __) async {
      await insertHeadingAfterSelection(editorState, 1);
    },
  ),
  SelectionMenuItem(
    getName: () => AppFlowyEditorL10n.current.heading2,
    icon: (editorState, isSelected, style) => SelectionMenuIconWidget(
      name: 'h2',
      isSelected: isSelected,
      style: style,
    ),
    keywords: ['heading 2, h2'],
    handler: (editorState, _, __) async {
      await insertHeadingAfterSelection(editorState, 2);
    },
  ),
];
