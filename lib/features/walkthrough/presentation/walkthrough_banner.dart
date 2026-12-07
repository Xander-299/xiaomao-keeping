/// 首启首页底部的「要不要导览」浮条（F7.25）。
///
/// 只在**全新安装**且没看过导览时出现一次；「开始」「自己逛逛」「✕」三个出口都只出现这一次
/// （选了就不再自动弹，入口留在「我的 → 新手导览」）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:yanxin/core/theme/tokens.dart';
import 'package:yanxin/core/theme/toon.dart';
import 'package:yanxin/features/walkthrough/application/walkthrough_controller.dart';

class WalkthroughBanner extends ConsumerWidget {
  const WalkthroughBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ToonPalette p = context.toon;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: p.brandTint,
          borderRadius: BorderRadius.circular(Tok.rLg),
          border: Border.all(color: p.brandDeep, width: Tok.bw),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '用 1 分钟带你转一圈？',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: p.brandInk,
                    ),
                  ),
                ),
                ToonPress(
                  dx: 0,
                  dy: 0,
                  onTap: () =>
                      ref.read(walkthroughProvider.notifier).dismissBanner(),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded, size: 16, color: p.ink2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '边做边学：记一笔、删一笔、长按日历、翻月，一共五步。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                fontWeight: FontWeight.w600,
                color: p.ink2,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: ToonButton(
                    label: '开始',
                    onPressed: () =>
                        ref.read(walkthroughProvider.notifier).start(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ToonButton(
                    label: '自己逛逛',
                    kind: ToonButtonKind.tonal,
                    onPressed: () =>
                        ref.read(walkthroughProvider.notifier).dismissBanner(),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
