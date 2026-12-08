import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';
import 'wg_button.dart';
import 'wg_icons.dart';
import 'wg_panel.dart';

Future<T?> showWgModal<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required Widget Function(BuildContext dialogContext) builder,
  double width = 560,
  bool dismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: title,
    barrierColor: const Color(0xB8000000),
    transitionDuration: const Duration(milliseconds: 110),
    pageBuilder: (dialogContext, _, _) {
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width, maxHeight: 680),
          child: Container(
            margin: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: WgColors.surface,
              borderRadius: BorderRadius.circular(WgRadius.lg),
              border: Border.all(color: WgColors.borderStrong, width: 1),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0xCC000000),
                  blurRadius: 32,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: WgSpace.lg,
                    vertical: WgSpace.md,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(title, style: WgText.pageTitle),
                            if (subtitle != null && subtitle.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 2),
                              Text(subtitle, style: WgText.muted),
                            ],
                          ],
                        ),
                      ),
                      WgIconButton(
                        icon: const WgIcon(
                          WgIconKind.close,
                          size: 14,
                          color: WgColors.textSecondary,
                        ),
                        onPressed: () => Navigator.of(dialogContext).pop(),
                      ),
                    ],
                  ),
                ),
                const WgDivider(),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(WgSpace.lg),
                    child: builder(dialogContext),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
