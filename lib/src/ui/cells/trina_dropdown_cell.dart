import 'dart:async';

import 'package:trina_grid/src/ui/cells/cell_text_style_resolver.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:trina_grid/trina_grid.dart';

class _PopupListScrollBehavior extends MaterialScrollBehavior {
  const _PopupListScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class TrinaDropdownCell<T> extends StatefulWidget {
  final TrinaGridStateManager stateManager;
  final TrinaCell cell;
  final TrinaColumn column;
  final TrinaRow row;
  final List<T> items;
  final List<T> Function(TrinaRow row, TrinaCell cell)? itemsProvider;
  final double width;
  final T? initialValue;
  final void Function(T) onItemSelected;
  final TrinaAutoCompleteItemBuilder<T> itemBuilder;
  final double maxHeight;
  final bool autoOpen;
  final TrinaAutocompleteOptionToString<T>? displayStringForOption;

  const TrinaDropdownCell({
    required this.stateManager,
    required this.cell,
    required this.column,
    required this.row,
    required this.items,
    this.itemsProvider,
    required this.width,
    required this.initialValue,
    required this.onItemSelected,
    required this.itemBuilder,
    required this.maxHeight,
    this.autoOpen = true,
    this.displayStringForOption,
    super.key,
  });

  @override
  State<TrinaDropdownCell<T>> createState() => _TrinaDropdownCellState<T>();
}

class _TrinaDropdownCellState<T> extends State<TrinaDropdownCell<T>> {
  final _textController = TextEditingController();
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;
  int _selectedIndex = -1;
  final ScrollController _scrollController = ScrollController();
  final List<GlobalKey> _itemKeys = [];
  late final FocusNode cellFocus;
  bool _isSelecting = false;
  dynamic _initialCellValue;

  List<T> get effectiveItems =>
      widget.itemsProvider?.call(widget.row, widget.cell) ?? widget.items;

  String get formattedValue =>
      widget.column.formattedValueForDisplayInEditing(widget.cell.value ?? '');

  @override
  void initState() {
    super.initState();
    cellFocus = FocusNode(onKeyEvent: _handleOnKey);

    cellFocus.addListener(() {
      if (cellFocus.hasFocus) {
        if (widget.autoOpen && !_isSelecting) {
          _showOverlay();
        }
      } else {
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted && !cellFocus.hasFocus) {
            if (!_isSelecting) {
              _restoreValue();
            }
            _hideOverlay();
          }
        });
      }
    });

    _textController.text = formattedValue;

    _initialCellValue = widget.cell.value;

    // Set selected index based on current value
    _updateSelectedIndex();
  }

  void _restoreValue() {
    if (!widget.stateManager.configuration.enableRestoreValueOnCancel) {
      return;
    }

    if (_textController.text == formattedValue) {
      return;
    }

    widget.stateManager.changeCellValue(
      widget.cell,
      _initialCellValue,
      notify: false,
    );

    _textController.text = formattedValue;
  }

  void _updateSelectedIndex() {
    final currentText = _textController.text;
    final items = effectiveItems;
    int matchIndex = -1;
    for (int i = 0; i < items.length; i++) {
      final itemText = widget.displayStringForOption != null
          ? widget.displayStringForOption!(items[i])
          : items[i].toString();
      if (itemText == currentText) {
        matchIndex = i;
        break;
      }
    }
    _selectedIndex = matchIndex != -1
        ? matchIndex
        : (items.isNotEmpty ? 0 : -1);
  }

  @override
  void dispose() {
    // If restore on cancel is enabled, restore before disposing if it was changed and not explicitly selected
    if (widget.stateManager.configuration.enableRestoreValueOnCancel &&
        !_isSelecting) {
      _restoreValue();
    }

    _hideOverlay();
    _scrollController.dispose();
    _textController.dispose();
    cellFocus.dispose();
    super.dispose();
  }

  void _hideOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _showOverlay() {
    if (_overlayEntry != null) return;

    if (effectiveItems.isEmpty) return;

    final RenderBox? renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final Size size = renderBox.size;
    final Offset offset = renderBox.localToGlobal(Offset.zero);
    final double screenHeight =
        MediaQuery.of(context).size.height -
        MediaQuery.of(context).viewInsets.bottom -
        MediaQuery.of(context).padding.bottom;
    final double spaceBelow = screenHeight - offset.dy - size.height;
    final double spaceAbove = offset.dy;

    bool showAbove = spaceBelow < widget.maxHeight && spaceAbove > spaceBelow;
    double availableSpace = showAbove ? spaceAbove : spaceBelow;
    double overlayHeight = widget.maxHeight <= availableSpace
        ? widget.maxHeight
        : availableSpace;

    final items = effectiveItems;
    _itemKeys.clear();
    _itemKeys.addAll(List.generate(items.length, (_) => GlobalKey()));

    _overlayEntry = OverlayEntry(
      builder: (BuildContext context) {
        return Stack(
          children: [
            GestureDetector(
              onTap: () {
                _restoreValue();
                _hideOverlay();
              },
              behavior: HitTestBehavior.opaque,
              child: Container(color: Colors.transparent),
            ),
            // Positioned.fill (not UnconstrainedBox): CompositedTransformFollower
            // shifts its child at paint time only, so the ancestor's hit-test box
            // stays at the Stack origin. Sizing that ancestor to the popup would
            // leave everything painted outside that phantom rect unclickable.
            Positioned.fill(
              child: CompositedTransformFollower(
                link: _layerLink,
                showWhenUnlinked: false,
                offset: showAbove
                    ? Offset(0, -overlayHeight)
                    : Offset(0, size.height),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: widget.width,
                    height: overlayHeight,
                    child: Material(
                      elevation: 4.0,
                      child: Scrollbar(
                        controller: _scrollController,
                        thumbVisibility: true,
                        child: ScrollConfiguration(
                          behavior: const _PopupListScrollBehavior(),
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: EdgeInsets.zero,
                            shrinkWrap: true,
                            itemCount: items.length,
                            itemBuilder: (BuildContext context, int index) {
                              final T option = items[index];
                              final bool isSelected = _selectedIndex == index;
                              return InkWell(
                                key: _itemKeys[index],
                                onTap: () => _selectOption(option),
                                onHover: (isHovering) {
                                  if (isHovering && _selectedIndex != index) {
                                    setState(() {
                                      _selectedIndex = index;
                                    });
                                    _overlayEntry?.markNeedsBuild();
                                  }
                                },
                                child: Container(
                                  alignment:
                                      widget.column.textAlign.alignmentValue,
                                  color: isSelected
                                      ? Theme.of(
                                          context,
                                        ).colorScheme.primary.withAlpha(38)
                                      : null,
                                  child: Padding(
                                    padding: const EdgeInsets.all(8.0),
                                    child: widget.itemBuilder(
                                      context,
                                      option,
                                      isSelected,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    Overlay.of(context).insert(_overlayEntry!);

    if (_selectedIndex != -1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToSelectedIndex();
      });
    }
  }

  void _scrollToSelectedIndex() {
    if (_selectedIndex >= 0 &&
        effectiveItems.isNotEmpty &&
        _itemKeys.length > _selectedIndex) {
      final key = _itemKeys[_selectedIndex];
      final context = key.currentContext;
      if (context != null) {
        Scrollable.ensureVisible(
          context,
          duration: const Duration(milliseconds: 20),
          curve: Curves.easeInOut,
        );
      }
    }
  }

  void _selectOption(T option, {bool isKeyboardSelection = false}) {
    _isSelecting = true;
    _hideOverlay();

    final displayString = widget.displayStringForOption != null
        ? widget.displayStringForOption!(option)
        : option.toString();

    _textController.text = displayString;

    widget.stateManager.handleAfterSelectingRow(widget.cell, option);

    final config = widget.stateManager.configuration;
    // Only skip re-requesting focus when Enter itself is expected to move
    // the current cell afterwards. A mouse click has no such follow-up
    // navigation event, so it must always reclaim focus here — otherwise
    // the cell ends up unfocused and the delayed restore-on-cancel logic
    // reverts the just-selected value back to the old one.
    final shouldMove =
        isKeyboardSelection &&
        (config.enterKeyAction.isEditingAndMoveDown ||
            config.enterKeyAction.isEditingAndMoveRight ||
            config.enterKeyAction.isEditingAndMoveUp ||
            config.enterKeyAction.isEditingAndMoveLeft) &&
        widget.column.enableEnterMoveCell;

    if (!shouldMove) {
      cellFocus.requestFocus();
    }

    widget.onItemSelected(option);

    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) _isSelecting = false;
    });
  }

  void _handleOnComplete() {
    if (_overlayEntry != null) {
      final items = effectiveItems;
      if (_selectedIndex != -1 && items.isNotEmpty) {
        _selectOption(items[_selectedIndex], isKeyboardSelection: true);
      } else {
        _hideOverlay();
      }
      return;
    }

    widget.stateManager.handleAfterSelectingRow(widget.cell, widget.cell.value);
  }

  KeyEventResult _handleOnKey(FocusNode node, KeyEvent event) {
    if (_overlayEntry != null) {
      final items = effectiveItems;
      if (event is KeyDownEvent || event is KeyRepeatEvent) {
        if (event.logicalKey == LogicalKeyboardKey.enter) {
          if (_selectedIndex != -1 && items.isNotEmpty) {
            // Broadcast with skipShortcutHandling so listeners get notified
            // but the shortcut handler won't double-move
            final keyManager = TrinaKeyManagerEvent(
              focusNode: node,
              event: event,
              sourceColumn: widget.column,
              sourceRow: widget.row,
              sourceCell: widget.cell,
              sourceRowIdx: widget.stateManager.refRows.indexOf(widget.row),
              sourceCellPosition: TrinaGridCellPosition(
                columnIdx: widget.stateManager.columnIndex(widget.column),
                rowIdx: widget.stateManager.refRows.indexOf(widget.row),
              ),
              skipShortcutHandling: true,
            );
            widget.stateManager.keyManager!.subject.add(keyManager);

            _selectOption(items[_selectedIndex], isKeyboardSelection: true);

            return KeyEventResult.handled;
          } else {
            _hideOverlay();
            return KeyEventResult.ignored;
          }
        } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          if (items.isNotEmpty && _selectedIndex < items.length - 1) {
            setState(() {
              _selectedIndex++;
            });
            _overlayEntry?.markNeedsBuild();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _scrollToSelectedIndex();
            });
            return KeyEventResult.handled;
          }
        } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          if (items.isNotEmpty && _selectedIndex > 0) {
            setState(() {
              _selectedIndex--;
            });
            _overlayEntry?.markNeedsBuild();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _scrollToSelectedIndex();
            });
            return KeyEventResult.handled;
          }
        } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
            event.logicalKey == LogicalKeyboardKey.arrowRight) {
          _restoreValue();
          _hideOverlay();
        } else if (event.logicalKey == LogicalKeyboardKey.escape) {
          _restoreValue();
          _hideOverlay();
          return KeyEventResult.handled;
        }
      }

      if (_overlayEntry == null) {
        // Fall through to grid navigation if overlay was closed
        var keyManager = TrinaKeyManagerEvent(
          focusNode: node,
          event: event,
          sourceColumn: widget.column,
          sourceRow: widget.row,
          sourceCell: widget.cell,
          sourceRowIdx: widget.stateManager.refRows.indexOf(widget.row),
          sourceCellPosition: TrinaGridCellPosition(
            columnIdx: widget.stateManager.columnIndex(widget.column),
            rowIdx: widget.stateManager.refRows.indexOf(widget.row),
          ),
        );
        widget.stateManager.keyManager!.subject.add(keyManager);
        return KeyEventResult.handled;
      }

      return KeyEventResult.ignored;
    } else {
      var keyManager = TrinaKeyManagerEvent(
        focusNode: node,
        event: event,
        sourceColumn: widget.column,
        sourceRow: widget.row,
        sourceCell: widget.cell,
        sourceRowIdx: widget.stateManager.refRows.indexOf(widget.row),
        sourceCellPosition: TrinaGridCellPosition(
          columnIdx: widget.stateManager.columnIndex(widget.column),
          rowIdx: widget.stateManager.refRows.indexOf(widget.row),
        ),
      );
      if (keyManager.isKeyUpEvent) return KeyEventResult.handled;

      if (event.logicalKey == LogicalKeyboardKey.space) {
        _showOverlay();
        return KeyEventResult.handled;
      }

      // Enter key is handled by _handleOnComplete.
      if (keyManager.isEnter) {
        final config = widget.stateManager.configuration;
        final shouldMove =
            config.enterKeyAction.isEditingAndMoveDown ||
            config.enterKeyAction.isEditingAndMoveRight ||
            config.enterKeyAction.isEditingAndMoveUp ||
            config.enterKeyAction.isEditingAndMoveLeft;

        if (!shouldMove) {
          return KeyEventResult.ignored;
        }
        // Broadcast with skipShortcutHandling — _handleOnComplete handles movement
        final enterEvent = TrinaKeyManagerEvent(
          focusNode: node,
          event: event,
          sourceColumn: widget.column,
          sourceRow: widget.row,
          sourceCell: widget.cell,
          sourceRowIdx: widget.stateManager.refRows.indexOf(widget.row),
          sourceCellPosition: TrinaGridCellPosition(
            columnIdx: widget.stateManager.columnIndex(widget.column),
            rowIdx: widget.stateManager.refRows.indexOf(widget.row),
          ),
          skipShortcutHandling: true,
        );
        widget.stateManager.keyManager!.subject.add(enterEvent);
        _handleOnComplete();
        return KeyEventResult.handled;
      }

      // ESC is propagated to grid focus handler.
      if (keyManager.isEsc) {
        _restoreValue();
        _hideOverlay();
      }

      widget.stateManager.keyManager!.subject.add(keyManager);
      return KeyEventResult.handled;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.stateManager.keepFocus && FocusScope.of(context).hasFocus) {
      cellFocus.requestFocus();
    }

    return CompositedTransformTarget(
      link: _layerLink,
      child: Container(
        alignment: Alignment.center,
        child: TrinaEditCellTextStyle(
          stateManager: widget.stateManager,
          style: widget.stateManager.configuration.style.cellTextStyle,
          builder: (style) => TextField(
            focusNode: cellFocus,
            controller: _textController,
            readOnly: true,
            onTap: () {
              widget.stateManager.setKeepFocus(true);
              _showOverlay();
            },
            style: style,
            decoration: const InputDecoration(
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              isDense: true,
              suffixIcon: Icon(Icons.arrow_drop_down),
              suffixIconConstraints: BoxConstraints(
                minWidth: 24,
                minHeight: 24,
              ),
            ),
            maxLines: 1,
            textAlignVertical: TextAlignVertical.center,
            textAlign: widget.column.textAlign.value,
          ),
        ),
      ),
    );
  }
}
