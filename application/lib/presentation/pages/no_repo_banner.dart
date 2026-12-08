import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';
import '../shell/wg_shell.dart';
import '../widgets/wg_button.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_panel.dart';

class WgNoRepoBanner extends StatelessWidget {
  const WgNoRepoBanner({super.key, this.featureTitle = 'Wineguard Workspace'});

  final String featureTitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: WgPanel(
          glowAccent: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const WgIcon(
                    WgIconKind.folderPlus,
                    size: 18,
                    color: WgColors.brand,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('No Active Repository', style: WgText.pageTitle),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Select a registered Wineguard repository from the title bar or initialize a project folder to inspect $featureTitle.',
                style: WgText.label,
              ),
              const SizedBox(height: 16),
              WgButton(
                label: 'Initialize Repository',
                pill: true,
                variant: WgButtonVariant.primary,
                onPressed: () => WineguardShell.openInitRepoModal(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
