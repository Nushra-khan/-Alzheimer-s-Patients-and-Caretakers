import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../features/profile/profile_avatar.dart';
import 'theme.dart';

/// Padding for a tab's scrolling content. The tab bar floats over the page,
/// so this leaves room to scroll the last item clear of it. Use it inside
/// `SafeArea(bottom: false)`.
EdgeInsets tabContentPadding(BuildContext context, {double horizontal = 20}) =>
    EdgeInsets.fromLTRB(
      horizontal,
      12,
      horizontal,
      20 + MediaQuery.paddingOf(context).bottom,
    );

/// The header shared by every tab. It is the same color as the page, so the
/// large title sits directly on it.
class TabHeader extends StatelessWidget implements PreferredSizeWidget {
  const TabHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final Widget subtitle;

  /// The signed-in person's profile picture.
  final Widget trailing;

  @override
  Size get preferredSize => const Size.fromHeight(84);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      automaticallyImplyLeading: false,
      toolbarHeight: 84,
      titleSpacing: 20,
      backgroundColor: AppTheme.backgroundLight,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      title: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 30,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1,
                    color: AppTheme.textPrimary,
                  ),
                ),
                subtitle,
              ],
            ),
          ),
          const SizedBox(width: 16),
          trailing,
        ],
      ),
    );
  }
}

/// Style for the line under the header title.
const tabHeaderSubtitleStyle = TextStyle(
  fontSize: 14,
  height: 1.3,
  fontWeight: FontWeight.w500,
  letterSpacing: -0.1,
  color: AppTheme.textSecondary,
);

/// The signed-in person's photo (or initial). Opens their profile.
class HeaderProfileButton extends StatelessWidget {
  const HeaderProfileButton({
    super.key,
    required this.name,
    required this.photoUrl,
    required this.onTap,
  });

  final String name;
  final String photoUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'My profile',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 50, height: 50),
      onPressed: onTap,
      icon: Container(
        padding: const EdgeInsets.all(2),
        decoration: const BoxDecoration(
          color: AppTheme.surfaceLight,
          shape: BoxShape.circle,
        ),
        child: ExcludeSemantics(
          child: MediaQuery.withNoTextScaling(
            child: ProfileAvatar(name: name, photoUrl: photoUrl, radius: 22),
          ),
        ),
      ),
    );
  }
}

class GlassTab {
  const GlassTab({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badgeCount = 0,
    this.isEmergency = false,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;

  /// Active items, such as alerts. Hidden when zero.
  final int badgeCount;

  /// Always red, so SOS is easy to find even when it is not selected.
  final bool isEmergency;
}

/// A floating, frosted tab bar. Use it with `Scaffold(extendBody: true)` so
/// the page shows through it.
class GlassTabBar extends StatelessWidget {
  const GlassTabBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<GlassTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _height = 68.0;
  static const _radius = BorderRadius.all(Radius.circular(34));

  @override
  Widget build(BuildContext context) {
    final solid = MediaQuery.highContrastOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final bottom = math.max(MediaQuery.viewPaddingOf(context).bottom, 12.0);
    final selected = tabs[selectedIndex];

    final bar = Container(
      height: _height,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        // Opaque enough to keep the labels readable over any content.
        color: AppTheme.surfaceLight.withValues(alpha: solid ? 1 : 0.86),
        borderRadius: _radius,
        border: Border.all(
          color: solid ? AppTheme.textSecondary : AppTheme.surfaceLight,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tabWidth = constraints.maxWidth / tabs.length;
          return Stack(
            children: [
              // The highlight slides to the selected tab.
              AnimatedPositionedDirectional(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                start: tabWidth * selectedIndex,
                top: 0,
                bottom: 0,
                width: tabWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected.isEmergency
                        ? AppTheme.alertRedContainer
                        : AppTheme.primaryContainer,
                    borderRadius: BorderRadius.circular(29),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, tab) in tabs.indexed)
                    Expanded(
                      child: _GlassTabButton(
                        tab: tab,
                        selected: index == selectedIndex,
                        onTap: () {
                          if (index != selectedIndex) {
                            HapticFeedback.selectionClick();
                          }
                          onSelected(index);
                        },
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );

    final floatingBar = Padding(
      padding: EdgeInsets.fromLTRB(14, 8, 14, bottom),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: _radius,
          boxShadow: [
            BoxShadow(
              color: AppTheme.onPrimaryContainer.withValues(alpha: 0.16),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: _radius,
          child: solid
              ? bar
              : BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: bar,
                ),
        ),
      ),
    );

    // The page fades out around the bar, so no half-hidden text shows below
    // it. The fade ignores touches.
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.75, 1],
                  colors: [
                    AppTheme.backgroundLight.withValues(alpha: 0),
                    AppTheme.backgroundLight.withValues(alpha: 0.94),
                    AppTheme.backgroundLight,
                  ],
                ),
              ),
            ),
          ),
        ),
        floatingBar,
      ],
    );
  }
}

class _GlassTabButton extends StatelessWidget {
  const _GlassTabButton({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  final GlassTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = tab.isEmergency
        ? AppTheme.alertRed
        : selected
        ? AppTheme.primaryDark
        : AppTheme.textSecondary;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: tab.badgeCount > 0
          ? '${tab.label}, ${tab.badgeCount} active'
          : tab.label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(29),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge(
                  isLabelVisible: tab.badgeCount > 0,
                  label: Text(
                    tab.badgeCount > 99 ? '99+' : '${tab.badgeCount}',
                    textScaler: TextScaler.noScaling,
                  ),
                  backgroundColor: AppTheme.alertRed,
                  child: Icon(
                    selected ? tab.selectedIcon : tab.icon,
                    size: 25,
                    color: color,
                  ),
                ),
                const SizedBox(height: 3),
                // The bar has a fixed height, so its labels grow only a
                // little and never wrap.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tab.label,
                      maxLines: 1,
                      softWrap: false,
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.1),
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
