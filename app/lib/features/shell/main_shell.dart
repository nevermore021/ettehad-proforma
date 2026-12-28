import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../catalog/catalog_screen.dart';
import '../home/home_screen.dart';
import '../invoices/invoices_screen.dart';
import '../more/more_screen.dart';
import '../scan/scan_sheet.dart';
import '../update/update_sheet.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  static const int _tabCount = 4;
  static const Duration _tabAnimation = Duration(milliseconds: 280);

  /// Tab currently shown (or selected on the bottom bar).
  int _index = 0;

  /// Tab a programmatic [PageController.animateToPage] is heading to. While
  /// this is set, intermediate `onPageChanged` callbacks are ignored so the
  /// nav highlight jumps straight to the tapped tab instead of flickering
  /// through every tab in between.
  int? _targetIndex;

  bool _autoCheckedUpdate = false;
  final PageController _pageController = PageController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_autoCheckedUpdate) {
        _autoCheckedUpdate = true;
        ref.read(updateControllerProvider.notifier).check(silent: true).then((
          _,
        ) {
          if (!mounted) return;
          if (ref.read(updateControllerProvider).forced) {
            showUpdateSheet(context, ref, lock: true);
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _go(int index) {
    if (index < 0 || index >= _tabCount) return;
    // Tapping the tab that is already selected (and not heading elsewhere) is
    // a no-op. If an animation is in flight towards another tab, the tap must
    // win even when `_index` happens to equal the tapped index mid-flight.
    if (index == _index && (_targetIndex == null || _targetIndex == index)) {
      return;
    }
    if (!_pageController.hasClients) {
      setState(() {
        _index = index;
        _targetIndex = null;
      });
      return;
    }
    final current = _pageController.page ?? _index.toDouble();
    final alreadyThere = (current - index).abs() < 0.001;
    setState(() {
      _index = index;
      _targetIndex = alreadyThere ? null : index;
    });
    if (alreadyThere) return;
    _pageController
        .animateToPage(
          index,
          duration: _tabAnimation,
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (!mounted) return;
          if (_targetIndex == index) {
            setState(() => _targetIndex = null);
          }
        });
  }

  /// A finger drag on the pager takes over from a programmatic tab animation:
  /// stop ignoring intermediate pages so the nav highlight follows the finger.
  /// Only pager notifications (`depth == 0`) count; drags on nested horizontal
  /// lists must not interfere with an in-flight tab animation.
  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth == 0 &&
        notification is ScrollStartNotification &&
        notification.dragDetails != null &&
        _targetIndex != null) {
      _targetIndex = null;
    }
    return false;
  }

  void _onPageChanged(int index) {
    final target = _targetIndex;
    // `animateToPage` across several tabs reports every page in between.
    // Keep the tapped tab highlighted until the target page is reached.
    if (target != null && index != target) return;
    if (target != null && index == target) {
      _targetIndex = null;
    }
    if (index != _index) setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      HomeScreen(
        key: const Key('page-home'),
        onOpenCatalog: () => _go(1),
        onOpenInvoices: () => _go(2),
        onOpenMore: () => _go(3),
      ),
      const CatalogScreen(key: Key('page-catalog')),
      const InvoicesScreen(key: Key('page-invoices')),
      const MoreScreen(key: Key('page-more')),
    ];
    return Scaffold(
      extendBody: true,
      backgroundColor: AppColors.navy900,
      body: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: PageView(
          key: const Key('main-pages'),
          controller: _pageController,
          clipBehavior: Clip.hardEdge,
          physics: const ClampingScrollPhysics(),
          onPageChanged: _onPageChanged,
          children: [for (final page in pages) _KeepAlivePage(child: page)],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: const Color(0xF20A172B),
          border: Border(
            top: BorderSide(
              color: Colors.white.withValues(alpha: 0.08),
              width: 0.8,
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, -6),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 68,
            child: Row(
              children: [
                _NavItem(
                  key: const Key('nav-home'),
                  icon: Icons.home_rounded,
                  outlineIcon: Icons.home_outlined,
                  label: 'خانه',
                  selected: _index == 0,
                  onTap: () => _go(0),
                ),
                _NavItem(
                  key: const Key('nav-catalog'),
                  icon: Icons.menu_book_rounded,
                  outlineIcon: Icons.menu_book_outlined,
                  label: 'قیمت‌نامه',
                  selected: _index == 1,
                  onTap: () => _go(1),
                ),
                _ScanNavButton(
                  key: const Key('nav-scan'),
                  onTap: () => showScanSheet(context, ref),
                ),
                _NavItem(
                  key: const Key('nav-invoices'),
                  icon: Icons.receipt_long_rounded,
                  outlineIcon: Icons.receipt_long_outlined,
                  label: 'پیش‌فاکتورها',
                  selected: _index == 2,
                  onTap: () => _go(2),
                ),
                _NavItem(
                  key: const Key('nav-more'),
                  icon: Icons.grid_view_rounded,
                  outlineIcon: Icons.grid_view_outlined,
                  label: 'بیشتر',
                  selected: _index == 3,
                  onTap: () => _go(3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps every tab's state alive inside the RTL-aware [PageView], so switching
/// tabs by swipe or by the bottom bar preserves scroll position and input.
class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});
  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    super.key,
    required this.icon,
    required this.outlineIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData outlineIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.blue300 : AppColors.textLow;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: 32,
          highlightColor: AppColors.blue400.withValues(alpha: 0.08),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.blue500.withValues(alpha: 0.15)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  selected ? icon : outlineIcon,
                  color: color,
                  size: 23,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontSize: 10.2,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanNavButton extends StatelessWidget {
  const _ScanNavButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        label: 'اسکن سند',
        child: InkResponse(
          onTap: onTap,
          radius: 34,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 46,
                height: 46,
                margin: const EdgeInsets.only(bottom: 1),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [Color(0xFF3C9BFF), Color(0xFF1456C7)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.blue500.withValues(alpha: 0.42),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.document_scanner_outlined,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              Text(
                'اسکن',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.blue300,
                  fontSize: 9.8,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
