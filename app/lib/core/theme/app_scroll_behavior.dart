import 'package:flutter/material.dart';

import 'app_colors.dart';

/// App-wide scroll behaviour.
///
/// Android 12+ uses [StretchingOverscrollIndicator] by default. The stretch
/// physically moves and clips list content during an overscroll. In RTL
/// horizontal lists (brand strip, category chips) that shows as the left side
/// of the content sliding behind the screen edge while swiping. This class
/// replaces the stretch with the classic glow: edge feedback stays, content
/// never moves outside the viewport.
class AzinScrollBehavior extends MaterialScrollBehavior {
  const AzinScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return GlowingOverscrollIndicator(
      axisDirection: details.direction,
      color: AppColors.blue400,
      child: child,
    );
  }
}
