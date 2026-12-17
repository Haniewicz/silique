// The route, layout and dismissal mechanics in this file are derived from
// Flutter's showMenu / _PopupMenuRoute / _PopupMenuRouteLayout
// (packages/flutter/lib/src/material/popup_menu.dart and
// packages/flutter/lib/src/widgets/routes.dart).
//
// Copyright 2014 The Flutter Authors. All rights reserved.
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
//
//     * Redistributions of source code must retain the above copyright
//       notice, this list of conditions and the following disclaimer.
//     * Redistributions in binary form must reproduce the above
//       copyright notice, this list of conditions and the following
//       disclaimer in the documentation and/or other materials provided
//       with the distribution.
//     * Neither the name of Google Inc. nor the names of its
//       contributors may be used to endorse or promote products derived
//       from this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
// AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
// IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
// ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE
// LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
// CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
// SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
// INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
// CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
// ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
// POSSIBILITY OF SUCH DAMAGE.

import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// Smoothly opening Silique action menu.
///
/// This is the app-owned replacement for the stock [showMenu] used by the
/// note/folder action menu (`_contextMenu` in `home.dart`). Flutter's
/// `_PopupMenuRoute` "unfolds" the card over 300 ms by growing it from zero
/// size (widthFactor/heightFactor) with a staggered fade per row, and the
/// screen clamp nudges the card upward while it grows. On a high-refresh
/// device that reads as an uneven opening rather than a drop in frame rate.
///
/// This route keeps the exact Silique look of the previous menu but opens the
/// whole card at its final size with a single fade + scale (0.94 → 1.0) from
/// the anchor corner, so no frame relayouts the card and no row is delayed.
///
/// The positioning, barrier, focus, semantics and theming behavior is a
/// faithful copy of the SDK `showMenu` / `_PopupMenu` / `_PopupMenuRouteLayout`
/// (Flutter 3.47, BSD-licensed); only the presentation animation and the
/// hard-coded Silique tokens differ.

const double _kMenuWidthStep = 56.0;
const double _kMenuMinWidth = 2.0 * _kMenuWidthStep;
const double _kMenuMaxWidth = 5.0 * _kMenuWidthStep;
const double _kMenuScreenPadding = 8.0;

/// Shows the Silique action menu anchored at [position] and resolves to the
/// value of the selected item, or `null` when dismissed.
Future<T?> showSiliqueMenu<T>({
  required BuildContext context,
  required RelativeRect position,
  required List<PopupMenuEntry<T>> items,
  String? semanticLabel,
  RouteSettings? routeSettings,
}) {
  assert(items.isNotEmpty);
  assert(debugCheckHasMaterialLocalizations(context));

  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      break;
    case TargetPlatform.android:
    case TargetPlatform.fuchsia:
    case TargetPlatform.linux:
    case TargetPlatform.windows:
      semanticLabel ??= MaterialLocalizations.of(context).popupMenuLabel;
  }

  final NavigatorState navigator = Navigator.of(context);
  return navigator.push(
    _SiliqueMenuRoute<T>(
      position: position,
      items: items,
      semanticLabel: semanticLabel,
      barrierLabel: MaterialLocalizations.of(context).menuDismissLabel,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      settings: routeSettings,
    ),
  );
}

class _SiliqueMenuRoute<T> extends PopupRoute<T> {
  _SiliqueMenuRoute({
    required this.position,
    required this.items,
    required this.semanticLabel,
    required this.barrierLabel,
    required this.capturedThemes,
    super.settings,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  final RelativeRect position;
  final List<PopupMenuEntry<T>> items;
  final String? semanticLabel;
  final CapturedThemes capturedThemes;

  CurvedAnimation? _animation;

  /// A single opening animation: the whole card fades and scales in, never
  /// relaying out per row or growing its bounds.
  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 120);

  @override
  Animation<double> createAnimation() {
    return _animation ??= CurvedAnimation(
      parent: super.createAnimation(),
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => null;

  @override
  final String barrierLabel;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final MediaQueryData mediaQuery = MediaQuery.of(context);
    final TextDirection textDirection = Directionality.of(context);
    final Widget menu = _SiliqueMenu<T>(
      items: items,
      semanticLabel: semanticLabel,
      animation: animation,
      scaleAlignment: _scaleAlignment(textDirection),
    );
    return MediaQuery.removePadding(
      context: context,
      removeTop: true,
      removeBottom: true,
      removeLeft: true,
      removeRight: true,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return CustomSingleChildLayout(
            delegate: _SiliqueMenuRouteLayout(
              position,
              textDirection,
              mediaQuery.padding,
              _avoidBounds(mediaQuery),
            ),
            child: capturedThemes.wrap(menu),
          );
        },
      ),
    );
  }

  /// The corner the card grows out of, mirroring the horizontal growth
  /// decision in [_SiliqueMenuRouteLayout.getPositionForChild].
  Alignment _scaleAlignment(TextDirection textDirection) {
    final bool growLeft;
    if (position.left > position.right) {
      growLeft = true;
    } else if (position.left < position.right) {
      growLeft = false;
    } else {
      growLeft = textDirection == TextDirection.rtl;
    }
    return growLeft ? Alignment.topRight : Alignment.topLeft;
  }

  Set<Rect> _avoidBounds(MediaQueryData mediaQuery) {
    return DisplayFeatureSubScreen.avoidBounds(mediaQuery).toSet();
  }

  @override
  void dispose() {
    _animation?.dispose();
    super.dispose();
  }
}

/// The whole card at its final size, wrapped in a single fade + scale so the
/// opening never changes its layout bounds or delays individual rows.
class _SiliqueMenu<T> extends StatelessWidget {
  const _SiliqueMenu({
    required this.items,
    required this.semanticLabel,
    required this.animation,
    required this.scaleAlignment,
  });

  final List<PopupMenuEntry<T>> items;
  final String? semanticLabel;
  final Animation<double> animation;
  final Alignment scaleAlignment;

  @override
  Widget build(BuildContext context) {
    // Follow the shared popup-menu theme (theme.dart popupMenuTheme) so this
    // menu cannot drift from the other menus when the tokens change.
    final PopupMenuThemeData theme = Theme.of(context).popupMenuTheme;
    final Widget card = ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: _kMenuMinWidth,
        maxWidth: _kMenuMaxWidth,
      ),
      child: IntrinsicWidth(
        stepWidth: _kMenuWidthStep,
        child: Semantics(
          role: SemanticsRole.menu,
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: semanticLabel,
          child: SingleChildScrollView(
            padding: theme.menuPadding ?? const EdgeInsets.all(8),
            child: ListBody(children: items),
          ),
        ),
      ),
    );

    return FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.94, end: 1.0).animate(animation),
        alignment: scaleAlignment,
        child: Material(
          color: theme.color ?? menuGraphite,
          surfaceTintColor: theme.surfaceTintColor ?? Colors.transparent,
          elevation: theme.elevation ?? 8,
          shadowColor: theme.shadowColor ?? Colors.black54,
          shape: theme.shape ?? menuShape,
          type: MaterialType.card,
          child: card,
        ),
      ),
    );
  }
}

/// Positioning of the menu on the screen — copied from the SDK
/// `_PopupMenuRouteLayout` minus the `initialValue`/`itemSizes` support that
/// Silique does not use.
class _SiliqueMenuRouteLayout extends SingleChildLayoutDelegate {
  _SiliqueMenuRouteLayout(
    this.position,
    this.textDirection,
    this.padding,
    this.avoidBounds,
  );

  /// Rectangle of the anchor, relative to the overlay's dimensions.
  final RelativeRect position;

  /// Whether to prefer growing to the left or to the right.
  final TextDirection textDirection;

  /// The padding of the unsafe area.
  final EdgeInsets padding;

  /// List of rectangles that we should avoid overlapping. Unusable screen area.
  final Set<Rect> avoidBounds;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    // The menu can be at most the size of the overlay minus 8.0 pixels in each
    // direction.
    return BoxConstraints.loose(constraints.biggest)
        .deflate(const EdgeInsets.all(_kMenuScreenPadding) + padding);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final double y = position.top;

    // Find the ideal horizontal position.
    // size: The size of the overlay.
    // childSize: The size of the menu, when fully open, as determined by
    // getConstraintsForChild.
    double x;
    if (position.left > position.right) {
      // Menu button is closer to the right edge, so grow to the left, aligned
      // to the right edge.
      x = size.width - position.right - childSize.width;
    } else if (position.left < position.right) {
      // Menu button is closer to the left edge, so grow to the right, aligned
      // to the left edge.
      x = position.left;
    } else {
      // Menu button is equidistant from both edges, so grow in reading
      // direction.
      x = switch (textDirection) {
        TextDirection.rtl => size.width - position.right - childSize.width,
        TextDirection.ltr => position.left,
      };
    }
    final Offset wantedPosition = Offset(x, y);
    final Offset originCenter = position.toRect(Offset.zero & size).center;
    final Iterable<Rect> subScreens =
        DisplayFeatureSubScreen.subScreensInBounds(
          Offset.zero & size,
          avoidBounds,
        );
    final Rect subScreen = _closestScreen(subScreens, originCenter);
    return _fitInsideScreen(subScreen, childSize, wantedPosition);
  }

  Rect _closestScreen(Iterable<Rect> screens, Offset point) {
    Rect closest = screens.first;
    for (final Rect screen in screens) {
      if ((screen.center - point).distance <
          (closest.center - point).distance) {
        closest = screen;
      }
    }
    return closest;
  }

  Offset _fitInsideScreen(Rect screen, Size childSize, Offset wantedPosition) {
    double x = wantedPosition.dx;
    double y = wantedPosition.dy;
    // Avoid going outside an area defined as the rectangle 8.0 pixels from the
    // edge of the screen in every direction.
    if (x < screen.left + _kMenuScreenPadding + padding.left) {
      x = screen.left + _kMenuScreenPadding + padding.left;
    } else if (x + childSize.width >
        screen.right - _kMenuScreenPadding - padding.right) {
      x = screen.right - childSize.width - _kMenuScreenPadding - padding.right;
    }
    if (y < screen.top + _kMenuScreenPadding + padding.top) {
      y = _kMenuScreenPadding + padding.top;
    } else if (y + childSize.height >
        screen.bottom - _kMenuScreenPadding - padding.bottom) {
      y =
          screen.bottom -
          childSize.height -
          _kMenuScreenPadding -
          padding.bottom;
    }

    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_SiliqueMenuRouteLayout oldDelegate) {
    return position != oldDelegate.position ||
        textDirection != oldDelegate.textDirection ||
        padding != oldDelegate.padding ||
        !setEquals(avoidBounds, oldDelegate.avoidBounds);
  }
}
