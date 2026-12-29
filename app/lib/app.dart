import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/state/app_state.dart';
import 'core/theme/app_scroll_behavior.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/auth_screen.dart';
import 'features/shell/main_shell.dart';
import 'features/splash/splash_screen.dart';
import 'features/update/update_gate.dart';

class AzinApp extends StatelessWidget {
  const AzinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'پیش‌فاکتور',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const AzinScrollBehavior(),
      theme: AppTheme.dark(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      locale: const Locale('fa', 'IR'),
      supportedLocales: const [Locale('fa', 'IR'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: media.textScaler.clamp(
              minScaleFactor: 0.85,
              maxScaleFactor: 1.25,
            ),
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: const RootGate(),
    );
  }
}

/// Splash → phone OTP auth → main shell, driven by the persisted session.
class RootGate extends ConsumerStatefulWidget {
  const RootGate({super.key});

  @override
  ConsumerState<RootGate> createState() => _RootGateState();
}

class _RootGateState extends ConsumerState<RootGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(appControllerProvider.notifier).init();
    });
  }

  @override
  Widget build(BuildContext context) {
    // Logout or an expired session clears `state.user`. Pushed screens and
    // modal sheets live on the root navigator ABOVE this gate, so without
    // popping them the login screen would be hidden underneath (and a user
    // whose token expired mid-screen would stay on that screen).
    ref.listen<AppState>(appControllerProvider, (previous, next) {
      if (previous?.user != null && next.user == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.of(context).popUntil((route) => route.isFirst);
        });
      }
    });
    final state = ref.watch(appControllerProvider);
    final Widget child;
    if (state.booting) {
      child = const SplashScreen(key: ValueKey('splash'));
    } else if (state.user == null) {
      child = const AuthScreen(key: ValueKey('auth'));
    } else {
      // Mandatory/signed update checks run before the shell is built. Optional
      // updates remain available through the in-app update sheet.
      child = const UpdateGate(
        key: ValueKey('update-gate'),
        child: MainShell(key: ValueKey('shell')),
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 380),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: child,
    );
  }
}
