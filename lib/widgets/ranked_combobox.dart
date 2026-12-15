import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/domain/ranking.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/widgets/text_input_revive.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class RankedCombobox extends StatefulWidget {
  const RankedCombobox({
    super.key,
    required this.label,
    required this.items,
    required this.focusNode,
    required this.controller,
    required this.onSelected,
    this.enabled = true,
    this.onSubmitted,
    this.style,
    this.itemStyleOf,
    this.emptyListLabel,
  });

  final String label;
  final List<RankedItem> items;
  final FocusNode focusNode;
  final TextEditingController controller;
  final ValueChanged<RankedItem?> onSelected;
  final bool enabled;
  final VoidCallback? onSubmitted;
  final TextStyle? style;

  /// Style for an option in the list; null keeps the theme's.
  final TextStyle? Function(RankedItem item)? itemStyleOf;

  /// Shown when [items] is empty, so an unused project still opens a list.
  final String? emptyListLabel;

  @override
  State<RankedCombobox> createState() => _RankedComboboxState();
}

class _RankedComboboxState extends State<RankedCombobox> {
  int _highlight = 0;
  String _highlightQuery = '';
  var _usedArrows = false;
  Timer? _moveOnTimer;
  Timer? _reviveTimer;
  final _scroll = ScrollController();

  /// Combo box: focus or a click lists every option. Typing narrows the list
  /// (case-insensitive contains). Cleared once the text moves on from what
  /// it held when the list opened.
  var _showAll = false;
  String _openedWith = '';

  /// What the list shows for [text]; Tab/Enter commit reads the same list.
  List<RankedItem> _options(String text) {
    if (_showAll && (text == _openedWith)) return widget.items;
    _showAll = false;
    return filterTypeahead(widget.items, text);
  }

  void _openAll() {
    _showAll = true;
    final c = widget.controller;
    _openedWith = c.text;
    final all = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    if (c.selection != all) {
      c.selection = all;
    } else {
      // RawAutocomplete rebuilds options only when the field text changes.
      // Select-all on an empty field is a no-op, so the overlay would stay
      // hidden (Harbor Logistics API after a project change, for example).
      // A distinct composing range notifies listeners without editing text.
      c.value = TextEditingValue(
        text: c.text,
        selection: all,
        composing: const TextRange(start: 0, end: 0),
      );
    }
    if (mounted) setState(() {});
    _scrollNameToStart();
  }

  void _scrollNameToStart() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(RankedCombobox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      oldWidget.focusNode.onKeyEvent = null;
      widget.focusNode.addListener(_onFocusChange);
    }
  }

  @override
  void dispose() {
    _moveOnTimer?.cancel();
    _reviveTimer?.cancel();
    _scroll.dispose();
    widget.focusNode.removeListener(_onFocusChange);
    widget.focusNode.onKeyEvent = null;
    super.dispose();
  }

  void _onFocusChange() {
    if (widget.focusNode.hasFocus) {
      _openAll();
      return;
    }
    // Blur: commit a match so Category can unlock without Tab. Text that
    // names nothing on the list is cleared: only existing items count.
    _showAll = false;
    if (widget.enabled && widget.controller.text.trim().isNotEmpty) {
      if (!_selectTypedMatch(widget.controller)) widget.controller.clear();
    }
    _scrollNameToStart();
    if (mounted) setState(() {});
  }

  void _commitExactName(String value) {
    final q = value.trim();
    if (q.isEmpty) {
      widget.onSelected(null);
      return;
    }
    final folded = halfwidthAsciiGlyphs(q).toLowerCase();
    final exact = widget.items
        .where(
          (item) =>
              item.id.isNotEmpty &&
              halfwidthAsciiGlyphs(item.name).toLowerCase() == folded,
        )
        .firstOrNull;
    if (exact != null) widget.onSelected(exact);
  }

  void _apply(RankedItem pick, TextEditingController textController) {
    widget.onSelected(pick);
    if (textController.text != pick.name) {
      textController.text = pick.name;
    }
  }

  bool _selectTypedMatch(TextEditingController textController) {
    final pick = typeaheadCommit(widget.items, textController.text);
    if (pick == null) {
      if (textController.text.trim().isNotEmpty) widget.onSelected(null);
      return false;
    }
    _apply(pick, textController);
    return true;
  }

  /// True when Tab/Enter may leave the field. Empty keeps the primed pick.
  bool _commitVisibleOrTyped(TextEditingController textController) {
    final q = textController.text.trim();
    if (q.isEmpty) return true;
    final listed = _options(textController.text);
    if (_usedArrows) {
      final i = _highlight;
      if (i >= 0 && i < listed.length) {
        final item = listed[i];
        if (item.id.isNotEmpty) {
          _apply(item, textController);
          return true;
        }
      }
    }
    return _selectTypedMatch(textController);
  }

  /// Move on to the next field. On the web a focus move made inside a list
  /// tap can leave the next field focused with no live text input; that
  /// field revives its input on tap (see reviveTextInputOnTap).
  void _moveOn() {
    final next = widget.onSubmitted;
    if (next == null) return;
    if (!kIsWeb) {
      next();
      return;
    }
    // On the web, wait until the browser has finished with the pointer
    // event that picked the option. Moving focus inside it (or on the next
    // frame) left Description focused with no live text input.
    _moveOnTimer?.cancel();
    _moveOnTimer = Timer(const Duration(milliseconds: 50), () {
      if (mounted) next();
    });
  }

  @override
  Widget build(BuildContext context) {
    final notify = widget.onSelected;
    return RawAutocomplete<RankedItem>(
      textEditingController: widget.controller,
      focusNode: widget.focusNode,
      displayStringForOption: (item) =>
          item.id.isEmpty ? widget.controller.text : item.name,
      optionsBuilder: (text) {
        if (text.text != _highlightQuery) {
          _highlightQuery = text.text;
          _highlight = 0;
          _usedArrows = false;
        }
        if (!widget.enabled) return const Iterable<RankedItem>.empty();
        final match = _options(text.text);
        if (match.isNotEmpty) return match;
        if (widget.items.isNotEmpty && text.text.trim().isNotEmpty) {
          return [RankedItem(id: '', name: Copy.noMatch, usageCount: 0)];
        }
        final emptyLabel = widget.emptyListLabel;
        if (widget.items.isEmpty && emptyLabel != null) {
          return [RankedItem(id: '', name: emptyLabel, usageCount: 0)];
        }
        return match;
      },
      onSelected: (item) {
        if (item.id.isEmpty) return;
        notify(item);
      },
      fieldViewBuilder: (context, textController, focus, onFieldSubmitted) {
        focus.onKeyEvent = (node, event) {
          if (event is KeyDownEvent || event is KeyRepeatEvent) {
            if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                event.logicalKey == LogicalKeyboardKey.arrowUp) {
              _usedArrows = true;
            }
          }
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.tab) {
            if (!_commitVisibleOrTyped(textController)) {
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        };
        final ellipsize =
            !focus.hasFocus &&
            MediaQuery.sizeOf(context).width <= 412 &&
            textController.text.isNotEmpty;
        final shownStyle =
            widget.style ?? Theme.of(context).textTheme.bodyLarge;
        return Stack(
          alignment: Alignment.centerLeft,
          children: [
            TextField(
              key: ValueKey(widget.label.toLowerCase()),
              controller: textController,
              focusNode: focus,
              enabled: widget.enabled,
              scrollController: _scroll,
              style: ellipsize
                  ? shownStyle?.copyWith(color: const Color(0x00000000))
                  : widget.style,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 80),
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: widget.label),
              onChanged: _commitExactName,
              onTap: () {
                _reviveTimer?.cancel();
                _reviveTimer = reviveTextInputOnTap(focus, textController);
              },

              onSubmitted: (_) {
                if (!_commitVisibleOrTyped(textController)) return;
                onFieldSubmitted();
                _moveOn();
              },
            ),
            if (ellipsize)
              Positioned.fill(
                child: IgnorePointer(
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: ''),
                    child: Text(
                      textController.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: shownStyle,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
      optionsViewBuilder: (context, choose, options) {
        // A click on a filled field lists everything. RawAutocomplete keeps
        // the options from the last text change, so the view shows the full
        // list itself; editing the text on focus to refresh them broke the
        // browser's text input on the web.
        final listed =
            _showAll &&
                widget.controller.text == _openedWith &&
                widget.items.isNotEmpty
            ? widget.items
            : options.toList(growable: false);
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            color: Paper.canvas,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: Paper.rule),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240, maxWidth: 360),
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 6),
                shrinkWrap: true,
                itemCount: listed.length,
                itemBuilder: (context, index) {
                  final item = listed[index];
                  final highlightedIndex = AutocompleteHighlightedOption.of(
                    context,
                  );
                  // Cache once for Tab/Enter commit; every cell sees the same index.
                  if (index == 0) _highlight = highlightedIndex;
                  final highlighted = highlightedIndex == index;
                  if (item.id.isEmpty) {
                    return Padding(
                      key: const ValueKey('no-match'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Text(
                        item.name,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    );
                  }
                  return InkWell(
                    key: ValueKey(item.id),
                    onTap: () {
                      // A pick closes the full list.
                      setState(() => _showAll = false);
                      choose(item);
                      // Keyboard picks move on to the next field. A mouse
                      // pick stays put on the web: moving focus from a list
                      // tap left Description with no live text input, so it
                      // could not be typed into. The next click moves on.
                      if (!kIsWeb) _moveOn();
                    },
                    child: AnimatedContainer(
                      key: highlighted
                          ? ValueKey('highlight-${item.id}')
                          : null,
                      duration: Motion.micro,
                      curve: Motion.out,
                      color: highlighted
                          ? Paper.ochre.withValues(alpha: 0.2)
                          : Colors.transparent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Text(
                        item.name,
                        style: widget.itemStyleOf?.call(item),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
