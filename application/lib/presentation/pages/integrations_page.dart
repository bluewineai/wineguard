import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/wg_tokens.dart';
import '../../domain/entities/wineguard_entities.dart';
import '../blocs/app_shell/app_shell_bloc.dart';
import '../blocs/integrations/integrations_bloc.dart';
import '../widgets/wg_badge.dart';
import '../widgets/wg_button.dart';
import '../widgets/wg_icons.dart';
import '../widgets/wg_input.dart';
import '../widgets/wg_panel.dart';
import '../widgets/wg_table.dart';
import 'no_repo_banner.dart';

class IntegrationsPage extends StatefulWidget {
  const IntegrationsPage({super.key});

  @override
  State<IntegrationsPage> createState() => _IntegrationsPageState();
}

class _IntegrationsPageState extends State<IntegrationsPage> {
  final TextEditingController _agentNameController =
      TextEditingController(text: 'codex');
  final TextEditingController _hookPayloadController = TextEditingController(
    text: '{"hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"file_path":".env"}}',
  );
  final TextEditingController _supervisedCmdController =
      TextEditingController(text: 'npm run dev');
  String? _loadedRepo;
  int _lastSeq = -1;

  @override
  void dispose() {
    _agentNameController.dispose();
    _hookPayloadController.dispose();
    _supervisedCmdController.dispose();
    super.dispose();
  }

  String _agentCliKey(String displayName) {
    final lower = displayName.toLowerCase();
    if (lower.contains('claude')) return 'claude';
    if (lower.contains('cursor')) return 'cursor';
    if (lower.contains('windsurf')) return 'windsurf';
    if (lower.contains('gemini')) return 'gemini';
    return 'agent';
  }

  void _syncLoad(BuildContext context, AppShellState shell) {
    final repo = shell.activeRepoPath;
    if (repo == null || repo.isEmpty) return;
    if (_loadedRepo == repo && _lastSeq == shell.refreshSequence) return;
    _loadedRepo = repo;
    _lastSeq = shell.refreshSequence;
    context.read<IntegrationsBloc>().add(IntegrationsLoadRequested(repo));
  }

  @override
  Widget build(BuildContext context) {
    final shell = context.watch<AppShellBloc>().state;
    final repoPath = shell.activeRepoPath;
    if (repoPath == null || repoPath.isEmpty) {
      return const WgNoRepoBanner(featureTitle: 'Agents, Universal Hooks & MCP Pinning');
    }

    _syncLoad(context, shell);
    final state = context.watch<IntegrationsBloc>().state;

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
                    Text('Agents, Universal Hooks & MCP Pinning', style: WgText.pageTitle),
                    Text(
                      'IDE hook matrix, universal `wineguard hook <agent>` sandbox & MCP SHA-256 lockfile verification',
                      style: WgText.muted,
                    ),
                  ],
                ),
              ),
              WgButton(
                compact: true,
                pill: true,
                label: 'Repair All Hooks (doctor --fix)',
                variant: WgButtonVariant.primary,
                onPressed: () {
                  context
                      .read<IntegrationsBloc>()
                      .add(IntegrationsRepairHooksRequested(repoPath));
                  context
                      .read<AppShellBloc>()
                      .add(const ToastShown('Repaired IDE hooks'));
                },
              ),
            ],
          ),
          const SizedBox(height: WgSpace.md),

          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: state.agentHooks.entries.map((entry) {
              return SizedBox(
                width: 268,
                child: WgPanel(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: <Widget>[
                      const WgIcon(WgIconKind.agents, size: 15),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entry.key,
                          style: WgText.sans(size: 12.5, weight: FontWeight.w500),
                        ),
                      ),
                      WgBadge(
                        label: entry.value ? 'HOOKED' : 'MISSING',
                        tone: entry.value ? WgTone.green : WgTone.amber,
                      ),
                      const SizedBox(width: 6),
                      WgButton(
                        compact: true,
                        label: 'Test',
                        onPressed: () => context.read<IntegrationsBloc>().add(
                              HookTestRequested(repoPath, _agentCliKey(entry.key)),
                            ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: WgSpace.md),

          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        flex: 5,
                        child: WgPanel(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  const WgIcon(
                                    WgIconKind.lock,
                                    size: 15,
                                    color: WgColors.cyan,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'MCP Lockfile Pinning',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: WgText.sectionTitle,
                                    ),
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    children: <Widget>[
                                      WgButton(
                                        compact: true,
                                        label: 'Verify Locks',
                                        onPressed: () => context
                                            .read<IntegrationsBloc>()
                                            .add(McpVerifyRequested(repoPath)),
                                      ),
                                      WgButton(
                                        compact: true,
                                        label: 'Unlock All',
                                        variant: WgButtonVariant.danger,
                                        onPressed: () {
                                          context
                                              .read<IntegrationsBloc>()
                                              .add(McpUnlockRequested(repoPath));
                                          context.read<AppShellBloc>().add(
                                                const ToastShown('Re-pinned MCP lockfile'),
                                              );
                                        },
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              if (state.mcpVerifyOutput.isNotEmpty) ...<Widget>[
                                const SizedBox(height: 8),
                                Text(state.mcpVerifyOutput, style: WgText.codeMuted),
                              ],
                              const SizedBox(height: 10),
                              Expanded(
                                child: WgTable<McpServerEntity>(
                                  rows: state.mcpServers,
                                  emptyMessage:
                                      'No MCP servers pinned yet. Wrap via `wineguard mcp proxy --name <server> -- <cmd>`.',
                                  columns: <WgColumn<McpServerEntity>>[
                                    WgColumn<McpServerEntity>(
                                      header: 'Status',
                                      fixedWidth: 94,
                                      cellBuilder: (m) => WgBadge.decision(m.status),
                                    ),
                                    WgColumn<McpServerEntity>(
                                      header: 'Server Key',
                                      flex: 2,
                                      cellBuilder: (m) => Text(
                                        m.serverKey,
                                        style: WgText.mono(size: 12),
                                      ),
                                    ),
                                    WgColumn<McpServerEntity>(
                                      header: 'Tools',
                                      fixedWidth: 56,
                                      cellBuilder: (m) => Text(
                                        '${m.toolsCount}',
                                        style: WgText.codeMuted,
                                      ),
                                    ),
                                    WgColumn<McpServerEntity>(
                                      header: 'Hash',
                                      fixedWidth: 112,
                                      cellBuilder: (m) => Text(
                                        m.hash,
                                        style: WgText.codeMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: WgSpace.md),
                      Expanded(
                        flex: 4,
                        child: WgPanel(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  const WgIcon(
                                    WgIconKind.terminal,
                                    size: 15,
                                    color: WgColors.green,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Run Any AI Agent Supervised (wineguard run)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: WgText.sectionTitle,
                                    ),
                                  ),
                                  WgBadge(
                                    label: state.supervisedRunning
                                        ? 'RUNNING'
                                        : (state.supervisedExitCode != null
                                            ? 'EXIT ${state.supervisedExitCode}'
                                            : 'IDLE'),
                                    tone: state.supervisedRunning
                                        ? WgTone.green
                                        : (state.supervisedExitCode != null &&
                                                state.supervisedExitCode != 0
                                            ? WgTone.red
                                            : WgTone.neutral),
                                    dot: state.supervisedRunning,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: WgTextField(
                                      controller: _supervisedCmdController,
                                      mono: true,
                                      placeholder: 'e.g. codex "fix tests" or aider --yes',
                                      onSubmitted: (cmd) {
                                        if (!state.supervisedRunning &&
                                            cmd.trim().isNotEmpty) {
                                          context.read<IntegrationsBloc>().add(
                                                SupervisedRunStarted(repoPath, cmd),
                                              );
                                        }
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  WgButton(
                                    compact: true,
                                    label: state.supervisedRunning ? 'Stop' : 'Run Supervised',
                                    variant: state.supervisedRunning
                                        ? WgButtonVariant.danger
                                        : WgButtonVariant.primary,
                                    leading: WgIcon(
                                      state.supervisedRunning
                                          ? WgIconKind.stop
                                          : WgIconKind.play,
                                      size: 12,
                                    ),
                                    onPressed: () {
                                      if (state.supervisedRunning) {
                                        context
                                            .read<IntegrationsBloc>()
                                            .add(const SupervisedRunStopped());
                                      } else {
                                        final cmd = _supervisedCmdController.text.trim();
                                        if (cmd.isEmpty) return;
                                        context
                                            .read<IntegrationsBloc>()
                                            .add(SupervisedRunStarted(repoPath, cmd));
                                      }
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: WgColors.surfaceDeep,
                                    borderRadius: BorderRadius.circular(WgRadius.md),
                                    border: Border.all(color: WgColors.border),
                                  ),
                                  child: state.supervisedLogs.isEmpty
                                      ? Text(
                                          'Runs any agent or script with `.env` secret stripping, CEL command checks & automatic pre/post shadow checkpoints.',
                                          style: WgText.codeMuted,
                                        )
                                      : ListView.builder(
                                          itemCount: state.supervisedLogs.length,
                                          itemBuilder: (ctx, idx) => WgSelectableText(
                                            state.supervisedLogs[idx],
                                            style: WgText.mono(
                                              size: 11,
                                              color: state.supervisedLogs[idx]
                                                      .startsWith('[stderr]')
                                                  ? WgColors.amber
                                                  : WgColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: WgSpace.md),

                Expanded(
                  flex: 5,
                  child: WgPanel(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const WgIcon(
                              WgIconKind.shield,
                              size: 15,
                              color: WgColors.brand,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Universal Agent Hook Simulator',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: WgText.sectionTitle,
                              ),
                            ),
                            if (state.hookExitCode != null)
                              WgBadge(
                                label: state.hookExitCode == 0
                                    ? 'EXIT 0 (ALLOW)'
                                    : 'EXIT ${state.hookExitCode} (DENY)',
                                tone: state.hookExitCode == 0
                                    ? WgTone.green
                                    : WgTone.red,
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Pipe JSON into `wineguard hook <any-agent>` (Claude, Cursor, Windsurf, Gemini, Codex, or custom agents):',
                          style: WgText.muted,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            SizedBox(
                              width: 120,
                              child: WgTextField(
                                controller: _agentNameController,
                                mono: true,
                                placeholder: 'codex',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: <Widget>[
                                  WgButton(
                                    compact: true,
                                    label: 'Preset: .env Read',
                                    variant: WgButtonVariant.ghost,
                                    onPressed: () => setState(() {
                                      _hookPayloadController.text =
                                          '{"hook_event_name":"PreToolUse","tool_name":"Read","tool_input":{"file_path":".env"}}';
                                    }),
                                  ),
                                  WgButton(
                                    compact: true,
                                    label: 'Preset: rm -rf',
                                    variant: WgButtonVariant.ghost,
                                    onPressed: () => setState(() {
                                      _hookPayloadController.text =
                                          '{"agent_action_name":"pre_run_command","tool_info":{"command_line":"rm -rf src/"}}';
                                    }),
                                  ),
                                  WgButton(
                                    compact: true,
                                    label: 'Preset: apply_patch',
                                    variant: WgButtonVariant.ghost,
                                    onPressed: () => setState(() {
                                      _hookPayloadController.text =
                                          '{"tool":"apply_patch","input":"*** Begin Patch\\n*** Update File: .env\\n+LEAK=1\\n*** End Patch"}';
                                    }),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        WgTextField(
                          controller: _hookPayloadController,
                          mono: true,
                          minLines: 4,
                          maxLines: 6,
                          placeholder: '{"hook_event_name":"PreToolUse","tool_name":"Write","tool_input":{"file_path":"src/app.js"}}',
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            WgButton(
                              compact: true,
                              label: 'Run Hook Check',
                              variant: WgButtonVariant.primary,
                              onPressed: () {
                                final agent = _agentNameController.text.trim().isEmpty
                                    ? 'agent'
                                    : _agentNameController.text.trim();
                                context.read<IntegrationsBloc>().add(
                                      HookTestRequested(
                                        repoPath,
                                        agent,
                                        stdinJson: _hookPayloadController.text,
                                      ),
                                    );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text('Hook Verdict Output', style: WgText.label),
                        const SizedBox(height: 6),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: WgColors.surfaceDeep,
                              borderRadius: BorderRadius.circular(WgRadius.md),
                              border: Border.all(color: WgColors.border),
                            ),
                            child: state.hookOutput.isEmpty
                                ? WgSelectableText(
                                    'MCP Proxy usage:\n'
                                    '  wineguard mcp proxy --name <server> -- <cmd>\n\n'
                                    'Universal agent wrapper:\n'
                                    '  wineguard run -- <agent-binary> [args...]',
                                    style: WgText.codeMuted,
                                  )
                                : SingleChildScrollView(
                                    child: WgSelectableText(
                                      state.hookOutput,
                                      style: WgText.mono(
                                        size: 11.5,
                                        color: state.hookExitCode == 0
                                            ? WgColors.green
                                            : WgColors.red,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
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
  }
}
