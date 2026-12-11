import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../base/micro_animations.dart';

class CustomTabBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const CustomTabBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final barWidth = screenWidth * 0.92;
    const paddingHorizontal = 6.0;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final clampedIndex = currentIndex.clamp(0, 3);
    final pillAlignX = -1.0 + (2.0 * clampedIndex / 3.0);

    return Positioned(
      bottom: bottomPadding > 0 ? bottomPadding + 10 : 48,
      left: (screenWidth - barWidth) / 2,
      child: RepaintBoundary(
        child: SizedBox(
          width: barWidth,
          height: 72,
          child: Stack(
            children: [
              // Background Layer (single frosted BackdropFilter pass for the whole bar)
              _buildOuterGlassBar(),

              // Active Pill Layer (lightweight translucent highlight over outer blur)
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(paddingHorizontal),
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 380),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment(pillAlignX, 0),
                    child: FractionallySizedBox(
                      widthFactor: 0.25,
                      heightFactor: 1.0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(29),
                          color: Colors.white.withValues(alpha: 0.12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.30),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Content Layer
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: paddingHorizontal),
                child: Row(
                  children: [
                    _buildTabItem(0, 'Dashboard', 'assets/dasborad.png'),
                    _buildTabItem(1, 'Accounts', 'assets/accounts.png'),
                    _buildTabItem(2, 'Analytics', 'assets/analytics.png'),
                    _buildTabItem(3, 'Categories', 'assets/catgorgy.png'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOuterGlassBar() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(36),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.3),
          width: 1.5,
        ),
        color: Colors.white.withValues(alpha: 0.05),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            offset: const Offset(0, 8),
            blurRadius: 24,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(36),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  Widget _buildTabItem(int index, String label, String assetName) {
    final isFocused = currentIndex == index;
    final unselectedColor = Colors.white.withValues(alpha: 0.6);
    final targetIconColor = isFocused ? const Color(0xFF7306DC) : unselectedColor;
    final targetLabelColor = isFocused ? Colors.white : unselectedColor;

    return Expanded(
      child: TactileScale(
        pressedScale: 0.90,
        duration: const Duration(milliseconds: 100),
        reverseDuration: const Duration(milliseconds: 160),
        onTap: () {
          HapticFeedback.lightImpact();
          onTap(index);
        },
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: targetIconColor),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          builder: (context, animIconColor, child) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedScale(
                  scale: isFocused ? 1.08 : 1.0,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  child: Image.asset(
                    assetName,
                    width: 24,
                    height: 24,
                    cacheWidth: 96,
                    color: animIconColor,
                  ),
                ),
                const SizedBox(height: 2),
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    style: TextStyle(
                      fontSize: 10,
                      color: targetLabelColor,
                      letterSpacing: 0.2,
                      fontWeight: isFocused ? FontWeight.w600 : FontWeight.normal,
                    ),
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
