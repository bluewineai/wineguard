import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/wg_tokens.dart';
import '../blocs/app_shell/app_shell_bloc.dart';
import '../blocs/policy/policy_bloc.dart';
import '../widgets/wg_badge.dart';
import '../widgets/wg_button.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_input.dart';
import '../widgets/wg_panel.dart';
import 'no_repo_banner.dart';

class PoliciesPage extends StatefulWidget {
  const PoliciesPage({super.key});

  @override
  State<PoliciesPage> createState() => _PoliciesPageState();
}

class _PoliciesPageState extends State<PoliciesPage> {
  final TextEditingController _yamlController = TextEditingController();
  final TextEditingController _timeoutController = TextEditingController();
  final TextEditingController _testFileController =
      TextEditingController(text: '.env');
  final TextEditingController _testToolController =
      TextEditingController(text: 'write_file');
  final TextEditingController _testCmdController = TextEditingController();
  final TextEditingController _ruleIdController = TextEditingController();
  final TextEditingController _ruleWhenController = TextEditingController();
  final TextEditingController _ruleMsgController = TextEditingController();
  final TextEditingController _aliasNameController = TextEditingController();
  final TextEditingController _aliasExpController = TextEditingController();

  String _onTimeout = 'deny';
  String _newRuleEffect = 'block';
  String? _loadedRepo;
  int _lastSeq = -1;
  String? _syncedYaml;

  @override
  void dispose() {
    _yamlController.dispose();
    _timeoutController.dispose();
    _testFileController.dispose();
    _testToolController.dispose();
    _testCmdController.dispose();
    _ruleIdController.dispose();
    _ruleWhenController.dispose();
    _ruleMsgController.dispose();
    _aliasNameController.dispose();
    _aliasExpController.dispose();
    super.dispose();
  }

  void _syncLoad(BuildContext context, AppShellState shell) {
    final repo = shell.activeRepoPath;
    if (repo == null || repo.isEmpty) return;
    if (_loadedRepo == repo && _lastSeq == shell.refreshSequence) return;
    _loadedRepo = repo;
    _lastSeq = shell.refreshSequence;
    context.read<PolicyBloc>().add(PolicyLoadRequested(repo));
  }

  void _appendRuleAndSave(BuildContext context, String repoPath) {
    final id = _ruleIdController.text.trim();
    final whenExpr = _ruleWhenController.text.trim();
    final msg = _ruleMsgController.text.trim();
    if (id.isEmpty || whenExpr.isEmpty) {
      context.read<AppShellBloc>().add(
            const ToastShown(
              'Rule ID and CEL expression are required',
              isError: true,
            ),
          );
      return;
    }

    var current = _yamlController.text;
    var indent = '  ';
    final rulesItemMatch = RegExp(
      r'^rules:\r?\n([ \t]+)-\s',
      multiLine: true,
    ).firstMatch(current);
    if (rulesItemMatch != null && rulesItemMatch.group(1) != null) {
      indent = rulesItemMatch.group(1)!;
    }
    final inner = '$indent  ';
    final snippet = '''
$indent- id: $id
${inner}action: $_newRuleEffect
${inner}match: "$whenExpr"
${inner}reason: "${msg.isNotEmpty ? msg : 'Blocked by CEL rule $id'}"
''';

    if (!current.contains('rules:')) {
      current = '${current.trimRight()}\n\nrules:\n$snippet';
    } else if (RegExp(r'^rules:\s*\[\s*\]\s*$', multiLine: true).hasMatch(current)) {
      current = current.replaceFirst(
        RegExp(r'^rules:\s*\[\s*\]\s*$', multiLine: true),
        'rules:\n$snippet',
      );
    } else {
      current = '${current.trimRight()}\n$snippet';
    }
    _yamlController.text = current;
    _ruleIdController.clear();
    _ruleWhenController.clear();
    _ruleMsgController.clear();
    context
        .read<PolicyBloc>()
        .add(PolicySaveAndValidateRequested(repoPath, current));
  }

  @override
  Widget build(BuildContext context) {
    final shell = context.watch<AppShellBloc>().state;
    final repoPath = shell.activeRepoPath;
    if (repoPath == null || repoPath.isEmpty) {
      return const WgNoRepoBanner(featureTitle: 'CEL Policy Studio');
    }

    _syncLoad(context, shell);

    return BlocConsumer<PolicyBloc, PolicyState>(
      listener: (context, state) {
        if (state.config != null && state.config!.rawYaml != _syncedYaml) {
          _syncedYaml = state.config!.rawYaml;
          _yamlController.text = state.config!.rawYaml;
          _timeoutController.text = state.config!.confirmTimeout;
          setState(() {
            final ot = state.config!.onTimeout.toLowerCase();
            _onTimeout = ot == 'allow' ? 'allow' : 'deny';
          });
        }
        if (state.toastMessage != null) {
          context.read<AppShellBloc>().add(
                ToastShown(state.toastMessage!, isError: state.toastIsError),
              );
          context.read<AppShellBloc>().add(const RefreshRequested());
        }
      },
      builder: (context, state) {
        final cfg = state.config;

        return Padding(
          padding: const EdgeInsets.all(WgSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Policy Studio (CEL + wineguard.yaml)',
                          style: WgText.pageTitle,
                        ),
                        Text(
                          'Declarative cel.dev/cel-go rules, timeouts, ignore patterns & command aliases',
                          style: WgText.muted,
                        ),
                      ],
                    ),
                  ),
                  WgButton(
                    compact: true,
                    pill: true,
                    label: 'Save & Validate',
                    variant: WgButtonVariant.primary,
                    leading: const WgIcon(
                      WgIconKind.check,
                      size: 13,
                      color: WgColors.textPrimary,
                    ),
                    onPressed: () => context.read<PolicyBloc>().add(
                          PolicySaveAndValidateRequested(
                            repoPath,
                            _yamlController.text,
                          ),
                        ),
                  ),
                ],
              ),
              const SizedBox(height: WgSpace.md),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      flex: 11,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            WgPanel(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Text(
                                    'CEL Policy Rules (${cfg?.rules.length ?? 0})',
                                    style: WgText.sectionTitle,
                                  ),
                                  const SizedBox(height: 8),
                                  if (cfg != null && cfg.rules.isNotEmpty)
                                    ...cfg.rules.map((r) {
                                      return Container(
                                        margin: const EdgeInsets.only(bottom: 6),
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: WgColors.surfaceDeep,
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: WgColors.border),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Row(
                                              children: <Widget>[
                                                Text(
                                                  r.id,
                                                  style: WgText.mono(
                                                    size: 12,
                                                    weight: FontWeight.w600,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                WgBadge.decision(
                                                  r.effect == 'block'
                                                      ? 'BLOCKED'
                                                      : (r.effect == 'confirm' || r.effect == 'escalate')
                                                          ? 'ESCALATED'
                                                          : r.effect == 'warn'
                                                              ? 'WARNED'
                                                              : 'ALLOWED',
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              r.when,
                                              style: WgText.mono(
                                                size: 11.5,
                                                color: WgColors.cyan,
                                              ),
                                            ),
                                            if (r.message.isNotEmpty)
                                              Text(r.message, style: WgText.muted),
                                          ],
                                        ),
                                      );
                                    }),
                                  const SizedBox(height: 8),
                                  const WgDivider(),
                                  const SizedBox(height: 8),
                                  Text('Add Visual CEL Rule', style: WgText.label),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: WgTextField(
                                          controller: _ruleIdController,
                                          mono: true,
                                          placeholder: 'rule_id',
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      WgSegmentedControl<String>(
                                        compact: true,
                                        value: _newRuleEffect,
                                        options: const <({
                                          String value,
                                          String label,
                                          Color? accentColor
                                        })>[
                                          (value: 'block', label: 'BLOCK', accentColor: WgColors.red),
                                          (value: 'confirm', label: 'CONFIRM', accentColor: WgColors.amber),
                                          (value: 'warn', label: 'WARN', accentColor: WgColors.cyan),
                                          (value: 'allow', label: 'ALLOW', accentColor: WgColors.green),
                                        ],
                                        onChanged: (v) =>
                                            setState(() => _newRuleEffect = v),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  WgTextField(
                                    controller: _ruleWhenController,
                                    mono: true,
                                    placeholder:
                                        'CEL expr e.g. tool.category == "write" && file.path.startsWith(".env")',
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: WgTextField(
                                          controller: _ruleMsgController,
                                          placeholder:
                                              'Human explanation when triggered',
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      WgButton(
                                        compact: true,
                                        label: 'Add Rule',
                                        variant: WgButtonVariant.primary,
                                        onPressed: () =>
                                            _appendRuleAndSave(context, repoPath),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: WgSpace.md),

                            WgPanel(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Text(
                                    'Policy Simulator (wineguard policy test)',
                                    style: WgText.sectionTitle,
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: WgTextField(
                                          controller: _testFileController,
                                          mono: true,
                                          placeholder: '--file path',
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: WgTextField(
                                          controller: _testToolController,
                                          mono: true,
                                          placeholder: '--tool name',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: WgTextField(
                                          controller: _testCmdController,
                                          mono: true,
                                          placeholder: '--cmd shell command (optional)',
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      WgButton(
                                        compact: true,
                                        label: 'Simulate',
                                        variant: WgButtonVariant.primary,
                                        onPressed: () =>
                                            context.read<PolicyBloc>().add(
                                                  PolicyTestSimulated(
                                                    repoPath,
                                                    filePath: _testFileController
                                                        .text
                                                        .trim(),
                                                    tool: _testToolController
                                                        .text
                                                        .trim(),
                                                    command: _testCmdController
                                                        .text
                                                        .trim(),
                                                  ),
                                                ),
                                      ),
                                    ],
                                  ),
                                  if (state.testOutput.isNotEmpty) ...<Widget>[
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: state.testOk
                                            ? WgColors.greenBg
                                            : WgColors.redBg,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: state.testOk
                                              ? WgColors.greenBorder
                                              : WgColors.redBorder,
                                        ),
                                      ),
                                      child: WgSelectableText(
                                        state.testOutput,
                                        style: WgText.mono(
                                          size: 11.5,
                                          color: state.testOk
                                              ? WgColors.green
                                              : WgColors.red,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: WgSpace.md),

                            WgPanel(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: Text(
                                          'Mode, Timeouts & Aliases',
                                          style: WgText.sectionTitle,
                                        ),
                                      ),
                                      WgSegmentedControl<String>(
                                        compact: true,
                                        value: (cfg?.mode == 'monitor' || cfg?.mode == 'unrestricted')
                                            ? cfg!.mode
                                            : 'enforce',
                                        options: const <({
                                          String value,
                                          String label,
                                          Color? accentColor
                                        })>[
                                          (value: 'enforce', label: 'ENFORCE', accentColor: WgColors.green),
                                          (value: 'monitor', label: 'MONITOR', accentColor: WgColors.amber),
                                          (value: 'unrestricted', label: 'UNRESTRICTED', accentColor: WgColors.red),
                                        ],
                                        onChanged: (v) => context
                                            .read<PolicyBloc>()
                                            .add(PolicyModeToggled(repoPath, v)),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: <Widget>[
                                      SizedBox(
                                        width: 110,
                                        child: WgTextField(
                                          controller: _timeoutController,
                                          mono: true,
                                          placeholder: '30s',
                                        ),
                                      ),
                                      WgSegmentedControl<String>(
                                        compact: true,
                                        value: _onTimeout == 'allow' ? 'allow' : 'deny',
                                        options: const <({
                                          String value,
                                          String label,
                                          Color? accentColor
                                        })>[
                                          (value: 'deny', label: 'ON TIMEOUT: DENY', accentColor: WgColors.red),
                                          (value: 'allow', label: 'ALLOW', accentColor: WgColors.green),
                                        ],
                                        onChanged: (v) =>
                                            setState(() => _onTimeout = v),
                                      ),
                                      WgButton(
                                        compact: true,
                                        label: 'Save Timeout',
                                        onPressed: () =>
                                            context.read<PolicyBloc>().add(
                                                  PolicyTimeoutSaved(
                                                    repoPath,
                                                    _timeoutController.text.trim(),
                                                    _onTimeout,
                                                  ),
                                                ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  const WgDivider(),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: <Widget>[
                                      SizedBox(
                                        width: 120,
                                        child: WgTextField(
                                          controller: _aliasNameController,
                                          mono: true,
                                          placeholder: 'Alias (st)',
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: WgTextField(
                                          controller: _aliasExpController,
                                          mono: true,
                                          placeholder: 'Expansion (status -s)',
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      WgButton(
                                        compact: true,
                                        label: 'Add Alias',
                                        onPressed: () {
                                          final name =
                                              _aliasNameController.text.trim();
                                          final exp =
                                              _aliasExpController.text.trim();
                                          if (name.isEmpty || exp.isEmpty) return;
                                          context.read<PolicyBloc>().add(
                                                PolicyAliasAdded(
                                                  repoPath,
                                                  name,
                                                  exp,
                                                ),
                                              );
                                          _aliasNameController.clear();
                                          _aliasExpController.clear();
                                        },
                                      ),
                                    ],
                                  ),
                                  if (cfg != null && cfg.aliases.isNotEmpty) ...<Widget>[
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: cfg.aliases.entries
                                          .map(
                                            (e) => WgButton(
                                              compact: true,
                                              monoLabel: true,
                                              label: '${e.key} -> ${e.value} ×',
                                              onPressed: () => context
                                                  .read<PolicyBloc>()
                                                  .add(
                                                    PolicyAliasDeleted(
                                                      repoPath,
                                                      e.key,
                                                    ),
                                                  ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: WgSpace.md),
                    Expanded(
                      flex: 10,
                      child: WgPanel(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Text(
                                  'wineguard.yaml',
                                  style: WgText.mono(
                                    size: 12.5,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                if (state.validateOutput.isNotEmpty)
                                  WgBadge(
                                    label: state.validateOk ? 'VALID' : 'INVALID',
                                    tone: state.validateOk
                                        ? WgTone.green
                                        : WgTone.red,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: WgTextField(
                                controller: _yamlController,
                                mono: true,
                                maxLines: null,
                                minLines: 20,
                                placeholder: 'version: 1\nmode: enforce\nrules: []',
                              ),
                            ),
                            if (state.validateOutput.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 8),
                              Text(
                                state.validateOutput,
                                style: WgText.mono(
                                  size: 11.5,
                                  color: state.validateOk
                                      ? WgColors.green
                                      : WgColors.red,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
