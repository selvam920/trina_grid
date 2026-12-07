import 'package:material_ui/material_ui.dart';
import 'package:trina_grid/trina_grid.dart';

abstract class PopupCell extends StatefulWidget {
  final TrinaGridStateManager stateManager;

  final TrinaCell cell;

  final TrinaColumn column;

  final TrinaRow row;

  const PopupCell({
    required this.stateManager,
    required this.cell,
    required this.column,
    required this.row,
    super.key,
  });
}

abstract interface class PopupCellProps {
  IconData? get popupMenuIcon;

  void openPopup(BuildContext context);
  void closePopup(BuildContext context);

  abstract final Widget defaultEditWidget;
}

mixin PopupCellState<T extends PopupCell> on State<T>
    implements PopupCellProps {
  late final TextEditingController textController;
  late final FocusNode textFocus;

  KeyEventResult handleOpeningPopupWithKeyboard(
    FocusNode node,
    KeyEvent event,
    bool isPopupOpen,
  ) {
    final trinaKeyEvent = TrinaKeyManagerEvent(focusNode: node, event: event);

    // Trigger onKeyPressed callback if it exists
    if (widget.cell.onKeyPressed != null && !trinaKeyEvent.isKeyUpEvent) {
      final keyEvent = TrinaGridOnKeyEvent(
        column: widget.column,
        row: widget.row,
        rowIdx: widget.stateManager.refRows.indexOf(widget.row),
        cell: widget.cell,
        event: event,
        isEnter: trinaKeyEvent.isEnter,
        isEscape: trinaKeyEvent.isEsc,
        isTab: trinaKeyEvent.isTab,
        isShiftPressed: trinaKeyEvent.isShiftPressed,
        isCtrlPressed: trinaKeyEvent.isCtrlPressed,
        isAltPressed: trinaKeyEvent.isAltPressed,
        logicalKey: event.logicalKey,
        currentValue: textController.text,
      );

      widget.cell.onKeyPressed!(keyEvent);
    }

    // If the cell is readOnly, do not open the popup.
    if (widget.cell.resolveReadOnly(row: widget.row, column: widget.column)) {
      node.unfocus();
      return KeyEventResult.ignored;
    }

    if (trinaKeyEvent.isSpace) {
      if (!isPopupOpen) {
        openPopup(context);
      }

      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  initState() {
    super.initState();

    textController = TextEditingController()
      ..text = widget.column.formattedValueForDisplayInEditing(
        widget.cell.value,
      );

    textFocus = FocusNode();
  }

  @override
  void dispose() {
    textController.dispose();
    textFocus.dispose();
    super.dispose();
  }

  void handleSelected(dynamic value) {
    widget.stateManager.handleAfterSelectingRow(widget.cell, value);

    textController.text = widget.column.formattedValueForDisplayInEditing(
      widget.cell.value,
    );

    widget.stateManager.setEditing(false);

    final config = widget.stateManager.configuration;
    final shouldMove =
        config.enterKeyAction.isEditingAndMoveDown ||
        config.enterKeyAction.isEditingAndMoveRight ||
        config.enterKeyAction.isEditingAndMoveUp ||
        config.enterKeyAction.isEditingAndMoveLeft;

    if (!shouldMove) {
      textFocus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Same guard as the text / dropdown cells: only while the grid's scope
    // holds focus, so a dialog or picker opened over the grid keeps its own.
    if (widget.stateManager.keepFocus && FocusScope.of(context).hasFocus) {
      textFocus.requestFocus();
    }
    final customRenderer =
        widget.column.editCellRenderer ?? widget.stateManager.editCellRenderer;
    if (customRenderer != null) {
      return customRenderer(
        defaultEditWidget,
        widget.cell,
        textController,
        textFocus,
        handleSelected,
      );
    }
    return defaultEditWidget;
  }
}
