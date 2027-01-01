import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/app_lock/presentation/widgets/pin_dots.dart';
import 'package:soplay/features/app_lock/presentation/widgets/pin_keypad.dart';

/// A PIN screen whose whole pad is on screen at any size: the keys shrink on a
/// short screen, the pad stands beside the words on a low wide one, and only
/// the words ever scroll.
class PinEntryLayout extends StatelessWidget {
  const PinEntryLayout({
    super.key,
    required this.title,
    required this.length,
    required this.filled,
    required this.errorTick,
    required this.onDigit,
    required this.onBackspace,
    this.subtitle,
    this.icon,
    this.error,
    this.onBiometric,
    this.footer,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final int length;
  final int filled;
  final int errorTick;
  final String? error;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback? onBiometric;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final height = constraints.maxHeight;
      if (constraints.maxWidth > height && height < 600) {
        return Row(
          children: [
            Expanded(child: _words(context, height, beside: true)),
            Expanded(child: Center(child: _pad(height - 8))),
          ],
        );
      }
      final room = height - (footer == null ? 0 : 48);
      return Column(
        children: [
          Expanded(child: _words(context, room, beside: false)),
          _pad(room * 0.5),
          ?footer,
          SizedBox(height: height < 640 ? 12 : 40),
        ],
      );
    },
  );

  Widget _pad(double height) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 400),
    child: PinKeypad(
      keySize: (height / 4 - PinKeypad.rowGap).clamp(48, PinKeypad.maxKeySize),
      onDigit: onDigit,
      onBackspace: onBackspace,
      onBiometric: onBiometric,
    ),
  );

  Widget _words(BuildContext context, double height, {required bool beside}) {
    final textScale = math.max(
      1.0,
      MediaQuery.textScalerOf(context).scale(14) / 14,
    );
    final tight = height / textScale < (beside ? 300 : 590);
    final message = error;
    return Column(
      mainAxisAlignment: beside
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(24, beside || tight ? 12 : 48, 24, 0),
            child: Column(
              children: [
                if (icon != null && !tight) ...[
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: AppColors.primary, size: 30),
                  ),
                  const SizedBox(height: 20),
                ],
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (subtitle case final text?) ...[
                  const SizedBox(height: 6),
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        SizedBox(height: tight ? 16 : 32),
        PinDots(length: length, filled: filled, errorTick: errorTick),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 22),
          child: message == null
              ? null
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    style: const TextStyle(
                      color: AppColors.error,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
        ),
        if (beside) ?footer,
      ],
    );
  }
}
