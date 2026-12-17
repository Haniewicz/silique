import 'dart:async';
import 'dart:math' as math;

import '../l10n/app_language.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:livemd_flutter/livemd_flutter.dart';

import 'theme.dart';

/// One surface for anchored menus, searchable choices and selection actions.
class SiliqueMenuSurface extends StatelessWidget {
  const SiliqueMenuSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(8),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Material(
      color: menuGraphite,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black54,
      shape: menuShape,
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// The ink target itself is rounded, not merely the icon/label inside it.
class SiliqueMenuRow extends StatelessWidget {
  const SiliqueMenuRow({
    super.key,
    required this.child,
    this.icon,
    this.subtitle,
    this.trailing,
    this.selected = false,
    this.enabled = true,
    this.destructive = false,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  });
  final Widget child;
  final IconData? icon;
  final Widget? subtitle, trailing;
  final bool selected, enabled, destructive;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final color = !enabled
        ? muted.withValues(alpha: .45)
        : destructive
        ? Colors.redAccent
        : Theme.of(context).colorScheme.onSurface;
    return Semantics(
      selected: selected,
      enabled: enabled,
      button: true,
      child: Material(
        color: selected ? accent.withValues(alpha: .13) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: enabled ? onTap : null,
          canRequestFocus: enabled,
          borderRadius: BorderRadius.circular(10),
          hoverColor: menuHover,
          focusColor: menuHover,
          splashColor: accent.withValues(alpha: .16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: padding,
              child: IconTheme(
                data: IconThemeData(
                  size: 20,
                  color: !enabled
                      ? color
                      : destructive
                      ? Colors.redAccent
                      : accent,
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 13, color: color),
                  child: Row(
                    children: [
                      if (icon != null) ...[
                        Icon(icon),
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            child,
                            if (subtitle != null)
                              DefaultTextStyle.merge(
                                style: TextStyle(
                                  fontSize: 11,
                                  color: enabled ? muted : color,
                                ),
                                child: subtitle!,
                              ),
                          ],
                        ),
                      ),
                      if (trailing != null)
                        trailing!
                      else if (selected)
                        const Icon(Icons.check, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

IconData siliqueActionIcon(Object? value) => switch (value) {
  'open' => Icons.open_in_new,
  'rename' => Icons.edit_outlined,
  'move' || 'folder' || 'reveal' => Icons.drive_file_move_outline,
  'color' => Icons.palette_outlined,
  'favorite' => Icons.push_pin_outlined,
  'export' => Icons.ios_share_outlined,
  'restore' => Icons.restore,
  'purge' || 'delete-hidden' => Icons.delete_forever_outlined,
  'trash' => Icons.delete_outline,
  'hide' || 'lock' => Icons.lock_outline,
  'password' => Icons.key_outlined,
  'sub' => Icons.create_new_folder_outlined,
  'new' => Icons.note_add_outlined,
  'updated' => Icons.update_outlined,
  'title' => Icons.sort_by_alpha,
  'created-asc' => Icons.arrow_upward_outlined,
  'created-desc' => Icons.arrow_downward_outlined,
  _ => Icons.folder_outlined,
};

class SiliquePopupItem<T> extends PopupMenuItem<T> {
  const SiliquePopupItem({
    super.key,
    super.value,
    super.enabled,
    required super.child,
    this.icon,
    this.selected = false,
    this.destructive = false,
  });
  final IconData? icon;
  final bool selected, destructive;
  @override
  PopupMenuItemState<T, SiliquePopupItem<T>> createState() =>
      _SiliquePopupItemState<T>();
}

class _SiliquePopupItemState<T>
    extends PopupMenuItemState<T, SiliquePopupItem<T>> {
  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return SiliqueMenuRow(
      icon: widget.icon ?? siliqueActionIcon(widget.value),
      enabled: widget.enabled,
      selected: widget.selected,
      destructive:
          widget.destructive ||
          widget.value == 'purge' ||
          widget.value == 'delete-hidden',
      onTap: handleTap,
      child: widget.child ?? const SizedBox.shrink(),
    );
  }
}

/// Integer route values deliberately distinguish a nullable choice from cancel.
class SiliqueChoiceItem<T> {
  const SiliqueChoiceItem({
    required this.value,
    required this.child,
    this.icon = Icons.folder_outlined,
    this.separatorBefore = false,
  });
  final T value;
  final Widget child;
  final IconData icon;
  final bool separatorBefore;
}

class SiliqueChoice<T> extends StatelessWidget {
  const SiliqueChoice({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.decoration,
    this.style,
    this.triggerBuilder,
  });
  final T value;
  final List<SiliqueChoiceItem<T>> items;
  final ValueChanged<T>? onChanged;
  final InputDecoration? decoration;
  final TextStyle? style;

  /// Replaces the selected item's [SiliqueChoiceItem.child] in the closed
  /// trigger only. The popup menu keeps rendering the item's full [child]
  /// unchanged. Useful when an item shows extra detail (e.g. a subtitle) in
  /// the menu but must stay one line in the trigger. It receives the resolved
  /// child (the selected item's child, or an empty placeholder when nothing
  /// is selected) and must return the widget to render.
  final Widget Function(Widget selectedChild)? triggerBuilder;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final selected = items.where((item) => item.value == value).firstOrNull;
    final selectedChild = selected?.child ?? const SizedBox.shrink();
    final trigger = Row(
      children: [
        Expanded(
          child: DefaultTextStyle.merge(
            style: style ?? const TextStyle(fontSize: 13),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: triggerBuilder?.call(selectedChild) ?? selectedChild,
          ),
        ),
        const SizedBox(width: 8),
        const Icon(Icons.expand_more, size: 18),
      ],
    );
    return PopupMenuButton<int>(
      enabled: onChanged != null,
      tooltip: decoration?.labelText ?? tr('Wybierz vault', 'Choose vault'),
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 420),
      onSelected: (index) => onChanged?.call(items[index].value),
      itemBuilder: (_) => [
        for (var i = 0; i < items.length; i++) ...[
          if (items[i].separatorBefore) const PopupMenuDivider(),
          SiliquePopupItem(
            value: i,
            icon: items[i].icon,
            selected: items[i].value == value,
            child: items[i].child,
          ),
        ],
      ],
      child: decoration == null
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: trigger,
            )
          : InputDecorator(
              decoration: decoration!.copyWith(enabled: onChanged != null),
              isEmpty: selected == null,
              child: trigger,
            ),
    );
  }
}

Widget siliqueSelectionToolbar(
  BuildContext context,
  TextSelectionToolbarAnchors anchors,
  List<ContextMenuButtonItem> items, {
  EditableTextState? editable,
}) => SiliqueSelectionToolbar(
  anchors: anchors,
  buttonItems: items,
  editable: editable,
);

class SiliqueSelectionToolbar extends StatefulWidget {
  const SiliqueSelectionToolbar({
    super.key,
    required this.anchors,
    required this.buttonItems,
    this.editable,
  });
  final TextSelectionToolbarAnchors anchors;
  final List<ContextMenuButtonItem> buttonItems;

  /// The field whose selection this toolbar belongs to. Used to keep the
  /// keyboard hidden while the selection is adjusted; optional so a synthetic
  /// toolbar can be built without a field.
  final EditableTextState? editable;

  // Material's TextSelectionToolbar lays its children out as one horizontal
  // strip clamped to a single row of 44px, which hid every row of this
  // vertical menu but the first ("Cofnij" was the only visible command).
  // Position the card directly with a custom layout delegate instead;
  // the constants mirror the Material toolbar's anchor padding.
  static const double _screenPadding = 8.0;

  /// Clearance above the selection top: no handles live there, so the same
  /// 8px gap Material reserves is enough.
  static const double _contentDistanceAbove = 8.0;

  /// Clearance below the selection bottom. Material's selection handles
  /// (`_kHandleSize = 22.0`) are anchored at the selection's bottom edge and
  /// extend 22px below `anchorBelow`, so the card must clear that handle plus
  /// the 8px gap to never cover them.
  static const double _contentDistanceBelow = 22.0 + 8.0;

  /// Conservative lower bound on the full menu height (each [SiliqueMenuRow]
  /// has a 48px minHeight plus the 16px [SiliqueMenuSurface] padding), used
  /// only to decide whether hiding the keyboard would release useful room.
  static double _estimateFullHeight(int itemCount) => itemCount * 48.0 + 16.0;

  /// Free space below which a side no longer fits a usable menu (one full row
  /// plus the surface padding). A narrower card would be an unusable sliver,
  /// so the degenerate case below takes the whole visible band instead.
  static const double _minUsableHeight = 48.0 + 16.0;

  @override
  State<SiliqueSelectionToolbar> createState() =>
      _SiliqueSelectionToolbarState();
}

/// Whether the platform shows a software keyboard that can reappear on
/// selection changes.
bool get _supportsSoftwareKeyboard => switch (defaultTargetPlatform) {
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => true,
  _ => false,
};

/// Keeps the keyboard hidden while a non-collapsed selection is being adjusted.
///
/// Flutter's `EditableText._handleSelectionChanged` calls `requestKeyboard()`
/// for every selection change, including `SelectionChangedCause.drag` from a
/// selection handle, so the framework sends `TextInput.show` even when the
/// selection toolbar hid the keyboard on purpose. While a selection is active
/// with the keyboard hidden this guard counteracts those shows; it disarms
/// itself when the selection collapses or the field loses focus, so a normal
/// tap still opens the keyboard.
class _SelectionKeyboardGuard {
  static EditableTextState? _editable;

  static void arm(EditableTextState editable) {
    if (!_supportsSoftwareKeyboard || identical(editable, _editable)) {
      return;
    }
    _disarm();
    _editable = editable;
    editable.widget.controller.addListener(_onValueChanged);
    editable.widget.focusNode.addListener(_onFocusChanged);
  }

  static void _disarm() {
    final editable = _editable;
    _editable = null;
    if (editable == null || !editable.mounted) {
      return;
    }
    editable.widget.controller.removeListener(_onValueChanged);
    editable.widget.focusNode.removeListener(_onFocusChanged);
  }

  static void _onValueChanged() {
    final editable = _editable;
    if (editable == null) {
      return;
    }
    if (!editable.mounted || editable.widget.controller.selection.isCollapsed) {
      _disarm();
      return;
    }
    // The controller notifies before EditableText calls requestKeyboard()
    // (which sends TextInput.show); defer the hide so it lands after it.
    scheduleMicrotask(_hide);
    WidgetsBinding.instance.addPostFrameCallback((_) => _hide());
  }

  static void _hide() {
    final editable = _editable;
    if (editable == null) {
      return;
    }
    if (!editable.mounted || editable.widget.controller.selection.isCollapsed) {
      _disarm();
      return;
    }
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide').ignore();
  }

  static void _onFocusChanged() {
    final editable = _editable;
    if (editable != null && !editable.widget.focusNode.hasFocus) {
      _disarm();
    }
  }
}

class _SiliqueSelectionToolbarState extends State<SiliqueSelectionToolbar> {
  /// Whether hiding the software keyboard was requested. Held on the [State]
  /// (not rebuilt in-place) so it survives overlay rebuilds triggered by the
  /// viewInsets change and cannot re-hide in a loop.
  bool _keyboardHidden = false;

  /// Hiding the keyboard is deliberately one-way. When the user starts dragging
  /// a selection handle, Flutter removes the toolbar (`SelectionOverlay
  /// .showMagnifier` -> `hideToolbar`), which would run [dispose]; restoring
  /// the keyboard there pops it back up mid-drag. So the toolbar never shows
  /// the keyboard again — it stays hidden until the selection collapses or the
  /// field loses focus (for example a tap in the field), which disarms the
  /// guard and lets a normal tap open the keyboard.
  void _scheduleHideKeyboard() {
    if (_keyboardHidden) {
      return;
    }
    _keyboardHidden = true;
    final editable = widget.editable;
    if (editable != null) {
      _SelectionKeyboardGuard.arm(editable);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      // A failed hide leaves the selection menu usable (the card simply keeps
      // the tighter side budget), so the error is deliberately swallowed.
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide').ignore();
    });
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final media = MediaQuery.of(context);
    final viewInsetsBottom = media.viewInsets.bottom;
    final paddingTop = media.padding.top;
    final viewportHeight = media.size.height;

    const double pad = SiliqueSelectionToolbar._screenPadding;
    const double gapAbove = SiliqueSelectionToolbar._contentDistanceAbove;
    const double gapBelow = SiliqueSelectionToolbar._contentDistanceBelow;

    // Visible vertical band the card may occupy; the keyboard (viewInsets)
    // carves area out of the bottom, and each edge is inset by the padding.
    final double visibleTop = paddingTop + pad;
    final double visibleBottom = viewportHeight - viewInsetsBottom - pad;

    // The selection's vertical extent, in screen coordinates. In Flutter
    // 3.47.7 `TextSelectionToolbarAnchors.fromSelection` always orders them
    // top -> bottom (primary = selectionRect.top, secondary = bottom), but the
    // min/max keeps the card off the text even if a caller or a future SDK
    // hands the pair over in the other order.
    final double primaryY = widget.anchors.primaryAnchor.dy;
    final double secondaryY = widget.anchors.secondaryAnchor?.dy ?? primaryY;
    final double selectionTop = math.min(primaryY, secondaryY);
    final double selectionBottom = math.max(primaryY, secondaryY);
    // A caret still yields a one-glyph-high interval (both anchors are set),
    // so this is mostly true; only primary-only anchors (secondary tap) or an
    // empty selection rect fall back to the whole-band branch below.
    final bool hasSelection = selectionTop < selectionBottom;

    // Clamp the selection into the visible band so a selection that already
    // lies under the keyboard positions the card inside the visible area.
    final double effTop = selectionTop.clamp(visibleTop, visibleBottom);
    final double effBottom = selectionBottom.clamp(visibleTop, visibleBottom);

    // A visible selection menu with the keyboard already hidden must keep it
    // hidden while the handles are adjusted (the framework would show it again
    // on every drag update). Arm the guard here as well as when we hide.
    final editable = widget.editable;
    if (hasSelection && viewInsetsBottom == 0 && editable != null) {
      _SelectionKeyboardGuard.arm(editable);
    }

    final double availableAbove = effTop - gapAbove - visibleTop;
    final double availableBelow = visibleBottom - effBottom - gapBelow;

    // Hide the keyboard only when it actually blocks useful room and only
    // once, so the hide -> inset-change -> rebuild cycle cannot loop.
    final double bestRoom = math.max(availableAbove, availableBelow);
    if (viewInsetsBottom > 0 &&
        !_keyboardHidden &&
        bestRoom <
            SiliqueSelectionToolbar._estimateFullHeight(
              widget.buttonItems.length,
            )) {
      _scheduleHideKeyboard();
    }

    final bool placeAbove = availableAbove >= availableBelow;

    // A text interval must stay fully visible: cap the card to the chosen
    // side's free space (it scrolls) so it can never cross the selection. When
    // there is no interval to protect (primary-only anchor from a secondary
    // tap) the card may use the whole visible band, matching the previous
    // full-menu behavior.
    final double bandHeight = math.max(0.0, visibleBottom - visibleTop);
    final double sideRoom = math.max(
      0.0,
      placeAbove ? availableAbove : availableBelow,
    );
    // Degenerate case: a selection taller than the visible band (a multi-screen
    // drag selection, or one still clamped under the keyboard) leaves no
    // usable room on either side. A card clipped to that sliver would be
    // invisible and unusable, so it takes the whole visible band and may
    // partly cover the selection — the only situation where that is allowed;
    // every other case keeps the card entirely above or below the text.
    final bool usefulSide =
        hasSelection && sideRoom >= SiliqueSelectionToolbar._minUsableHeight;
    final double cardMaxHeight = usefulSide ? sideRoom : bandHeight;

    return CustomSingleChildLayout(
      delegate: _VisibleAreaToolbarDelegate(
        anchorX: widget.anchors.primaryAnchor.dx,
        effTop: effTop,
        effBottom: effBottom,
        visibleTop: visibleTop,
        visibleBottom: visibleBottom,
        gapAbove: gapAbove,
        gapBelow: gapBelow,
        placeAbove: placeAbove,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: cardMaxHeight),
        child: SiliqueMenuSurface(
          child: SizedBox(
            width: 250,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in widget.buttonItems)
                    SiliqueMenuRow(
                      icon: switch (item.type) {
                        ContextMenuButtonType.cut => Icons.content_cut,
                        ContextMenuButtonType.copy => Icons.copy_outlined,
                        ContextMenuButtonType.paste =>
                          Icons.content_paste_outlined,
                        ContextMenuButtonType.selectAll => Icons.select_all,
                        ContextMenuButtonType.delete => Icons.delete_outline,
                        _ => Icons.text_fields,
                      },
                      enabled: item.onPressed != null,
                      onTap: item.onPressed,
                      child: Text(
                        AdaptiveTextSelectionToolbar.getButtonLabel(
                          context,
                          item,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A [SingleChildLayoutDelegate] that positions the selection toolbar card
/// entirely above the top of the selection or below its bottom, always clamped
/// within the visible viewport (avoiding the software keyboard area).
class _VisibleAreaToolbarDelegate extends SingleChildLayoutDelegate {
  const _VisibleAreaToolbarDelegate({
    required this.anchorX,
    required this.effTop,
    required this.effBottom,
    required this.visibleTop,
    required this.visibleBottom,
    required this.gapAbove,
    required this.gapBelow,
    required this.placeAbove,
  });

  final double anchorX;
  final double effTop;
  final double effBottom;
  final double visibleTop;
  final double visibleBottom;
  final double gapAbove;
  final double gapBelow;
  final bool placeAbove;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return constraints.loosen();
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final double y;
    if (placeAbove) {
      y = effTop - gapAbove - childSize.height;
    } else {
      y = effBottom + gapBelow;
    }

    // Keep the card inside the visible band. For a text interval the child
    // height is already capped to the chosen side's free space, so this clamp
    // cannot push the card onto the selection; for the whole-band branch
    // (primary-only anchors / the degenerate fallback) it only keeps the menu
    // on screen.
    final double minY = visibleTop;
    final double maxY = math.max(minY, visibleBottom - childSize.height);
    final double clampedY = y.clamp(minY, maxY);

    // Horizontal: center on the selection, clamped to screen padding. The
    // upper bound is floored at the lower one so a viewport narrower than the
    // card cannot make clamp throw.
    final double minX = SiliqueSelectionToolbar._screenPadding;
    final double maxX = math.max(
      minX,
      size.width - childSize.width - SiliqueSelectionToolbar._screenPadding,
    );
    final double x = (anchorX - childSize.width / 2).clamp(minX, maxX);

    return Offset(x, clampedY);
  }

  @override
  bool shouldRelayout(_VisibleAreaToolbarDelegate oldDelegate) {
    return anchorX != oldDelegate.anchorX ||
        effTop != oldDelegate.effTop ||
        effBottom != oldDelegate.effBottom ||
        visibleTop != oldDelegate.visibleTop ||
        visibleBottom != oldDelegate.visibleBottom ||
        gapAbove != oldDelegate.gapAbove ||
        gapBelow != oldDelegate.gapBelow ||
        placeAbove != oldDelegate.placeAbove;
  }
}

/// Every platform gets the same full edit menu; commands that cannot run are
/// present but disabled instead of being omitted.
Widget siliqueTextContextMenu(
  BuildContext context,
  EditableTextState editable,
) => siliqueSelectionToolbar(
  context,
  editable.contextMenuAnchors,
  desktopTextContextMenuItems(
    editable,
    undoLabel: tr('Cofnij', 'Undo'),
    redoLabel: tr('Ponów', 'Redo'),
    deleteLabel: tr('Usuń', 'Delete'),
  ),
  editable: editable,
);
