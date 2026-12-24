import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../widgets/common.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AppBackground(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _controller,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, -4 * _controller.value),
                  child: child,
                ),
                child: const AppLogo(size: 112, glow: true),
              ),
              const SizedBox(height: 24),
              Text(
                'پیش‌فاکتور',
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  color: AppColors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'سامانه هوشمند قیمت و صدور پیش‌فاکتور',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: AppColors.silver, fontSize: 12.6),
              ),
              const SizedBox(height: 6),
              Text(
                'آذین نیو پایپ ایران',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppColors.gold,
                  letterSpacing: 1.2,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 42),
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: AppColors.blue400.withValues(alpha: 0.9),
                  backgroundColor: AppColors.navy700,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'در حال اتصال امن به سرور…',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.textMid, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
