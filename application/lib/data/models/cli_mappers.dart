import 'dart:convert';

import 'package:yaml/yaml.dart';

import '../../domain/entities/wineguard_entities.dart';

/// Pure mappers translating CLI JSON/YAML/stdout payloads into immutable Domain
/// entities without exposing DTO concerns above the Data layer.
abstract final class CliMappers {
  static RepoStatusEntity statusFromJson(Map<String, dynamic> json) {
    final rawAccount = json['account'] is Map
        ? Map<String, dynamic>.from(json['account'] as Map)
        : null;
    return RepoStatusEntity(
      repoRoot: json['repo_root'] as String? ?? '',
      workspaceId: json['workspace_id'] as String? ?? '',
      workspaceSlug: json['workspace_slug'] as String? ?? '',
      mode: (json['mode'] as String? ?? 'enforce').toLowerCase(),
      latestStep: (json['latest_step'] as num?)?.toInt() ?? 0,
      blockedSteps: (json['blocked_steps'] as num?)?.toInt() ?? 0,
      ruleCount: (json['rule_count'] as num?)?.toInt() ?? 0,
      watcher: (json['watcher'] as String? ?? 'OFFLINE').toUpperCase(),
      mcpWrapped: (json['mcp_wrapped'] as num?)?.toInt() ?? 0,
      hasConflict: json['has_conflict'] as bool? ?? false,
      inBisect: json['in_bisect'] as bool? ?? false,
      loggedIn: json['logged_in'] as bool? ?? false,
      licenseValid: json['license_valid'] as bool? ?? false,
      account: rawAccount == null
          ? const AccountInfoEntity(email: '', org: '', plan: '', machines: 0)
          : AccountInfoEntity(
              email: rawAccount['email'] as String? ?? '',
              org: rawAccount['org'] as String? ?? '',
              plan: rawAccount['plan'] as String? ?? '',
              machines: (rawAccount['machines'] as num?)?.toInt() ?? 0,
            ),
    );
  }

  static List<StepRecordEntity> stepsFromJsonString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == 'null') return const <StepRecordEntity>[];
    final decoded = jsonDecode(trimmed);
    if (decoded is! List) return const <StepRecordEntity>[];

    final out = decoded.whereType<Map>().map((entry) {
      final json = Map<String, dynamic>.from(entry);
      return StepRecordEntity(
        stepId: (json['step_id'] as num?)?.toInt() ?? 0,
        prevHash: json['prev_hash'] as String? ?? '',
        entryHash: json['entry_hash'] as String? ?? '',
        timestamp: DateTime.tryParse(json['timestamp'] as String? ?? ''),
        snapshotHash: json['snapshot_hash'] as String? ?? '',
        branch: json['branch'] as String? ?? 'main',
        agent: json['agent'] as String? ?? '',
        tool: json['tool'] as String? ?? '',
        target: json['target'] as String? ?? '',
        decision: (json['decision'] as String? ?? 'ALLOWED').toUpperCase(),
        matchedRuleId: json['matched_rule_id'] as String? ?? '',
        reason: json['reason'] as String? ?? '',
        linesAdded: (json['lines_added'] as num?)?.toInt() ?? 0,
        linesDeleted: (json['lines_deleted'] as num?)?.toInt() ?? 0,
      );
    }).toList();

    // Order newest -> oldest so Timeline displays recent steps first and
    // ComputeRepoMetricsUseCase time buckets (steps.reversed) sweep oldest -> newest.
    out.sort((a, b) => b.stepId.compareTo(a.stepId));
    return out;
  }

  static List<SearchResultEntity> searchResultsFromJsonString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == 'null') {
      return const <SearchResultEntity>[];
    }
    try {
      final decoded = jsonDecode(trimmed);
      final List<dynamic> list;
      if (decoded is List) {
        list = decoded;
      } else if (decoded is Map && decoded['matches'] is List) {
        list = decoded['matches'] as List<dynamic>;
      } else {
        return const <SearchResultEntity>[];
      }
      return list.whereType<Map>().map((m) {
        final map = Map<String, dynamic>.from(m);
        return SearchResultEntity(
          stepId: (map['step_id'] as num?)?.toInt() ?? 0,
          tool: map['tool'] as String? ?? '',
          target: map['target'] as String? ?? '',
          excerpt: map['excerpt'] as String? ?? '',
        );
      }).toList(growable: false);
    } catch (_) {
      final out = <SearchResultEntity>[];
      final re = RegExp(r'^#?(\d+)\s+(\S+)\s+(.*)$');
      for (final rawLine in trimmed.split(RegExp(r'\r?\n'))) {
        final line = rawLine.trim();
        if (line.isEmpty || line.toLowerCase().contains('no matching steps')) {
          continue;
        }
        final match = re.firstMatch(line);
        if (match != null) {
          out.add(
            SearchResultEntity(
              stepId: int.tryParse(match.group(1)!) ?? 0,
              tool: match.group(2)!.trim(),
              target: match.group(3)!.trim(),
              excerpt: match.group(3)!.trim(),
            ),
          );
        }
      }
      return out;
    }
  }

  static ConflictStateEntity conflictFromJson(Map<String, dynamic> json) {
    final raw = json['conflicts'];
    final entries = <ConflictEntryEntity>[];
    if (raw is Map) {
      for (final val in raw.values) {
        if (val is Map) {
          final m = Map<String, dynamic>.from(val);
          entries.add(
            ConflictEntryEntity(
              path: m['path'] as String? ?? '',
              oursBlob: m['ours_blob'] as String? ?? '',
              theirsBlob: m['theirs_blob'] as String? ?? '',
              baseBlob: m['base_blob'] as String? ?? '',
              isBinary: m['is_binary'] as bool? ?? false,
            ),
          );
        }
      }
    }
    return ConflictStateEntity(
      operation: json['operation'] as String? ?? '',
      branch: json['branch'] as String? ?? '',
      target: json['target'] as String? ?? '',
      conflicts: entries,
    );
  }

  static BisectStateEntity bisectFromJson(Map<String, dynamic> json) {
    return BisectStateEntity(
      active: json['active'] as bool? ?? false,
      originalBranch: json['original_branch'] as String? ?? '',
      goodStepId: (json['good_step_id'] as num?)?.toInt() ?? 0,
      badStepId: (json['bad_step_id'] as num?)?.toInt() ?? 0,
      candidates: (json['candidates'] as List<dynamic>? ?? const <dynamic>[])
          .map((e) => (e as num).toInt())
          .toList(growable: false),
      lowIdx: (json['low_idx'] as num?)?.toInt() ?? 0,
      highIdx: (json['high_idx'] as num?)?.toInt() ?? 0,
      currentIdx: (json['current_idx'] as num?)?.toInt() ?? 0,
      firstBad: (json['first_bad'] as num?)?.toInt(),
    );
  }

  static List<DoctorCheckEntity> doctorChecksFromJsonString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == 'null') return const <DoctorCheckEntity>[];
    final decoded = jsonDecode(trimmed);
    if (decoded is! List) return const <DoctorCheckEntity>[];
    return decoded.whereType<Map>().map((m) {
      final map = Map<String, dynamic>.from(m);
      return DoctorCheckEntity(
        name: map['name'] as String? ?? '',
        status: (map['status'] as String? ?? 'PASS').toUpperCase(),
        detail: map['detail'] as String? ?? '',
      );
    }).toList(growable: false);
  }

  static List<RepoEntryEntity> reposFromRegistryJsonString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const <RepoEntryEntity>[];
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map || decoded['repos'] is! Map) {
      return const <RepoEntryEntity>[];
    }
    final repos = Map<String, dynamic>.from(decoded['repos'] as Map);
    final entries = repos.values.whereType<Map>().map((m) {
      final map = Map<String, dynamic>.from(m);
      return RepoEntryEntity(
        repoHash: map['repo_hash'] as String? ?? '',
        absPath: map['abs_path'] as String? ?? '',
        repoName: map['repo_name'] as String? ?? '',
        workspaceId: map['workspace_id'] as String? ?? '',
        workspaceSlug: map['workspace_slug'] as String? ?? '',
        lastActive: DateTime.tryParse(map['last_active'] as String? ?? ''),
      );
    }).toList();

    entries.sort((a, b) {
      final ta = a.lastActive ?? DateTime.fromMillisecondsSinceEpoch(0);
      final tb = b.lastActive ?? DateTime.fromMillisecondsSinceEpoch(0);
      return tb.compareTo(ta);
    });
    return entries;
  }

  static List<BranchEntity> branchesFromOutput(String output) {
    final trimmed = output.trim();
    if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['branches'] is List)
                ? decoded['branches'] as List<dynamic>
                : const <dynamic>[];
        if (list.isNotEmpty) {
          return list
              .map((item) {
                if (item is Map) {
                  final m = Map<String, dynamic>.from(item);
                  return BranchEntity(
                    name: m['name'] as String? ?? '',
                    isCurrent: m['current'] as bool? ??
                        m['is_current'] as bool? ??
                        false,
                    headStep: '${m['head_step'] ?? m['head'] ?? ''}',
                  );
                }
                final s = '$item'.trim();
                final isCurr = s.startsWith('*');
                return BranchEntity(
                  name: s.replaceFirst(RegExp(r'^\*\s*'), ''),
                  isCurrent: isCurr,
                  headStep: '',
                );
              })
              .where((b) => b.name.isNotEmpty)
              .toList(growable: false);
        }
      } catch (_) {}
    }
    final out = <BranchEntity>[];
    for (final raw in output.split(RegExp(r'\r?\n'))) {
      final line = raw.trimRight();
      if (line.trim().isEmpty || line.contains('No shadow branches')) continue;
      final isCurrent = line.trimLeft().startsWith('*');
      final cleaned = line.trimLeft().replaceFirst(RegExp(r'^\*\s*'), '').trim();
      final parts = cleaned.split(RegExp(r'\s+'));
      if (parts.isNotEmpty && parts.first.isNotEmpty) {
        out.add(
          BranchEntity(
            name: parts.first,
            isCurrent: isCurrent,
            headStep: parts.length > 1 ? parts.sublist(1).join(' ') : '',
          ),
        );
      }
    }
    return out;
  }

  static List<StashEntity> stashesFromOutput(String output) {
    final trimmed = output.trim();
    if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['stashes'] is List)
                ? decoded['stashes'] as List<dynamic>
                : const <dynamic>[];
        if (list.isNotEmpty) {
          return list
              .asMap()
              .entries
              .map((entry) {
                final item = entry.value;
                if (item is Map) {
                  final m = Map<String, dynamic>.from(item);
                  return StashEntity(
                    ref: m['ref'] as String? ?? 'stash@{${entry.key}}',
                    summary: m['summary'] as String? ?? m['hash'] as String? ?? '',
                  );
                }
                return StashEntity(
                  ref: 'stash@{${entry.key}}',
                  summary: '$item'.trim(),
                );
              })
              .where((s) => s.summary.isNotEmpty)
              .toList(growable: false);
        }
      } catch (_) {}
    }
    final out = <StashEntity>[];
    for (final raw in output.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty ||
          line.toLowerCase().contains('no stash') ||
          line.toLowerCase().contains('stash is empty')) {
        continue;
      }
      final colonIdx = line.indexOf(':');
      if (colonIdx > 0) {
        out.add(
          StashEntity(
            ref: line.substring(0, colonIdx).trim(),
            summary: line.substring(colonIdx + 1).trim(),
          ),
        );
      } else {
        out.add(StashEntity(ref: 'stash@{${out.length}}', summary: line));
      }
    }
    return out;
  }

  static List<String> tagsFromOutput(String output) {
    final trimmed = output.trim();
    if (trimmed.isEmpty || trimmed == 'null') return const <String>[];
    if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['tags'] is List)
                ? decoded['tags'] as List<dynamic>
                : const <dynamic>[];
        return list
            .map((e) => e is Map ? '${e['name'] ?? ''}' : '$e'.trim())
            .where((t) => t.isNotEmpty)
            .toList(growable: false);
      } catch (_) {}
    }
    return output
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !e.toLowerCase().contains('no tags'))
        .toList(growable: false);
  }

  static List<ReflogEntity> reflogFromOutput(String output) {
    final trimmed = output.trim();
    if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['entries'] is List)
                ? decoded['entries'] as List<dynamic>
                : const <dynamic>[];
        if (list.isNotEmpty) {
          return list.whereType<Map>().map((item) {
            final m = Map<String, dynamic>.from(item);
            return ReflogEntity(
              hash: m['hash'] as String? ?? m['new_hash'] as String? ?? '',
              selector: m['selector'] as String? ?? 'HEAD@{0}',
              action: m['action'] as String? ?? m['detail'] as String? ?? '',
            );
          }).toList(growable: false);
        }
      } catch (_) {}
    }
    final out = <ReflogEntity>[];
    final re = RegExp(r'^([a-fA-F0-9]+)\s+(HEAD@\{\d+\}):\s*(.*)$');
    for (final raw in output.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final match = re.firstMatch(line);
      if (match != null) {
        out.add(
          ReflogEntity(
            hash: match.group(1)!,
            selector: match.group(2)!,
            action: match.group(3)!,
          ),
        );
      }
    }
    return out;
  }

  static List<McpServerEntity> mcpServersFromOutput(String output) {
    final trimmed = output.trim();
    if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        final List<dynamic> list = decoded is List
            ? decoded
            : (decoded is Map && decoded['servers'] is List)
                ? decoded['servers'] as List<dynamic>
                : const <dynamic>[];
        if (list.isNotEmpty) {
          return list.whereType<Map>().map((item) {
            final m = Map<String, dynamic>.from(item);
            final poisoned = m['poisoned'] as bool? ?? false;
            return McpServerEntity(
              status: (m['status'] as String?)?.toUpperCase() ??
                  (poisoned ? 'POISONED' : 'PINNED'),
              hash: m['schema_hash'] as String? ?? m['hash'] as String? ?? '',
              toolsCount: (m['tool_count'] as num?)?.toInt() ??
                  (m['tools_count'] as num?)?.toInt() ??
                  0,
              serverKey:
                  m['server_key'] as String? ?? m['key'] as String? ?? '',
            );
          }).toList(growable: false);
        }
      } catch (_) {}
    }
    final out = <McpServerEntity>[];
    final re = RegExp(r'^(PINNED|POISONED)\s+([a-fA-F0-9]+)\s+tools=(\d+)\s+(.+)$');
    for (final raw in output.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      final match = re.firstMatch(line);
      if (match != null) {
        out.add(
          McpServerEntity(
            status: match.group(1)!,
            hash: match.group(2)!,
            toolsCount: int.tryParse(match.group(3)!) ?? 0,
            serverKey: match.group(4)!.trim(),
          ),
        );
      }
    }
    return out;
  }

  static List<LogLineEntity> logLinesFromOutput(String rawOutput) {
    final out = <LogLineEntity>[];
    for (final raw in rawOutput.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      try {
        final decoded = jsonDecode(line);
        if (decoded is Map) {
          out.add(
            LogLineEntity(
              timestamp: decoded['timestamp'] as String? ?? '',
              level: (decoded['level'] as String? ?? 'INFO').toUpperCase(),
              component: decoded['component'] as String? ?? '',
              message: decoded['message'] as String? ?? line,
              raw: line,
            ),
          );
          continue;
        }
      } catch (_) {}
      out.add(
        LogLineEntity(
          timestamp: '',
          level: line.contains('ERROR')
              ? 'ERROR'
              : line.contains('WARN')
                  ? 'WARN'
                  : 'INFO',
          component: 'cli',
          message: line,
          raw: line,
        ),
      );
    }
    return out;
  }

  static PolicyConfigEntity policyFromYamlString(String rawYaml) {
    if (rawYaml.trim().isEmpty) {
      return const PolicyConfigEntity(
        mode: 'enforce',
        confirmTimeout: '30s',
        onTimeout: 'block',
        ignorePatterns: <String>[],
        rules: <PolicyRuleEntity>[],
        aliases: <String, String>{},
        rawYaml: '',
      );
    }

    final doc = loadYaml(rawYaml);
    if (doc is! YamlMap) {
      return PolicyConfigEntity(
        mode: 'enforce',
        confirmTimeout: '30s',
        onTimeout: 'block',
        ignorePatterns: const <String>[],
        rules: const <PolicyRuleEntity>[],
        aliases: const <String, String>{},
        rawYaml: rawYaml,
      );
    }

    final rules = <PolicyRuleEntity>[];
    final rawRules = doc['rules'] ?? doc['policies'];
    if (rawRules is YamlList) {
      for (var i = 0; i < rawRules.length; i++) {
        final item = rawRules[i];
        if (item is YamlMap) {
          final rawId = '${item['id'] ?? ''}'.trim();
          final effect = '${item['action'] ?? item['effect'] ?? 'warn'}'
              .trim()
              .toLowerCase();
          final whenExpr = '${item['match'] ?? item['when'] ?? ''}'.trim();
          final msg = '${item['reason'] ?? item['message'] ?? ''}'.trim();
          rules.add(
            PolicyRuleEntity(
              id: rawId.isNotEmpty ? rawId : 'rule-${i + 1}',
              effect: effect,
              when: whenExpr,
              message: msg,
            ),
          );
        }
      }
    }

    final ignores = <String>[];
    final rawIgnore = doc['ignore'];
    if (rawIgnore is YamlList) {
      for (final p in rawIgnore) {
        ignores.add('$p');
      }
    }

    final aliases = <String, String>{};
    final rawAliases = doc['aliases'];
    if (rawAliases is YamlMap) {
      for (final entry in rawAliases.entries) {
        aliases['${entry.key}'] = '${entry.value}';
      }
    }

    return PolicyConfigEntity(
      mode: '${doc['mode'] ?? 'enforce'}',
      confirmTimeout: '${doc['confirm_timeout'] ?? '30s'}',
      onTimeout: '${doc['on_timeout'] ?? 'block'}',
      ignorePatterns: ignores,
      rules: rules,
      aliases: aliases,
      rawYaml: rawYaml,
    );
  }

  static List<WorkingStatusFileEntity> workingStatusFromOutput(String output) {
    final out = <WorkingStatusFileEntity>[];
    for (final raw in output.split(RegExp(r'\r?\n'))) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) continue;
      final match = RegExp(r'^\s*([AMDU?]{1,2})\s+(.+)$').firstMatch(line);
      if (match != null) {
        out.add(
          WorkingStatusFileEntity(
            code: match.group(1)!,
            path: match.group(2)!.trim(),
          ),
        );
      }
    }
    return out;
  }

  static ReleaseManifestEntity releaseManifestFromJson(Map<String, dynamic> json) {
    final rawPlatforms = json['platforms'];
    final parsed = <String, ReleaseArtifactEntity>{};
    if (rawPlatforms is Map) {
      for (final entry in rawPlatforms.entries) {
        final key = entry.key.toString();
        final value = entry.value;
        if (value is Map) {
          final map = Map<String, dynamic>.from(value);
          parsed[key] = ReleaseArtifactEntity(
            platform: key,
            url: (map['url'] as String? ?? '').trim(),
            sha256: (map['sha256'] as String? ?? '').trim().toLowerCase(),
            sizeBytes: (map['size_bytes'] as num?)?.toInt(),
          );
        }
      }
    }
    return ReleaseManifestEntity(
      version: normalizeVersion(json['version'] as String? ?? ''),
      publishedAt: json['published_at'] as String? ?? '',
      changelog: (json['changelog'] ?? json['notes']) as String? ?? '',
      platforms: parsed,
    );
  }

  static String accountSummaryFromOutput(String output) {
    final trimmed = output.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('{')) {
      try {
        final map = jsonDecode(trimmed) as Map<String, dynamic>;
        final acct = map['account'] is Map
            ? Map<String, dynamic>.from(map['account'] as Map)
            : map;
        final loggedIn = map['logged_in'] as bool? ??
            ((acct['email'] as String? ?? '').isNotEmpty);
        if (!loggedIn) return 'Status: OFFLINE (Logged Out)';
        return <String>[
          if ((acct['email'] as String? ?? '').isNotEmpty)
            'Email: ${acct['email']}',
          if ((acct['org'] ?? acct['org_name'] ?? '').toString().isNotEmpty)
            'Org: ${acct['org'] ?? acct['org_name']}',
          if ((acct['plan'] as String? ?? '').isNotEmpty)
            'Plan: ${(acct['plan'] as String).toUpperCase()}',
          if ((acct['machines'] ?? acct['machine_slot_usage'] ?? '')
              .toString()
              .isNotEmpty)
            'Machines: ${acct['machines'] ?? acct['machine_slot_usage']}',
          if ((acct['machine_id'] as String? ?? '').isNotEmpty)
            'Machine ID: ${acct['machine_id']}',
        ].join('\n');
      } catch (_) {}
    }
    return trimmed;
  }

  static String showOrDiffFromOutput(String output) {
    final trimmed = output.trim();
    if (trimmed.startsWith('{')) {
      try {
        final map = jsonDecode(trimmed) as Map<String, dynamic>;
        final diff = map['diff'] as String? ?? '';
        final header = <String>[
          if (map['step_id'] != null) 'Step #${map['step_id']}',
          if (map['tool'] != null) '${map['tool']}',
          if (map['target'] != null) '${map['target']}',
          if (map['decision'] != null) '${map['decision']}',
        ].join(' · ');
        if (header.isNotEmpty && diff.isNotEmpty) return '$header\n\n$diff';
        if (diff.isNotEmpty) return diff;
      } catch (_) {}
    }
    return output;
  }

  static PendingEscalationEntity? pendingEscalationFromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final id = map['id'] as String? ?? '';
      if (id.isEmpty) return null;
      return PendingEscalationEntity(
        id: id,
        repoRoot: map['repo_root'] as String? ?? '',
        agent: map['agent'] as String? ?? 'agent',
        tool: map['tool'] as String? ?? '',
        target: map['target'] as String? ?? '',
        ruleId: map['rule_id'] as String? ?? '',
        message: map['message'] as String? ?? '',
        timeoutSec: (map['timeout_sec'] as num?)?.toInt() ?? 45,
        createdAt: DateTime.tryParse(map['created_at'] as String? ?? ''),
        expiresAt: DateTime.tryParse(map['expires_at'] as String? ?? ''),
      );
    } catch (_) {
      return null;
    }
  }

  static String normalizeVersion(String raw) {
    final trimmed = raw.trim();
    return trimmed.startsWith('v') || trimmed.startsWith('V')
        ? trimmed.substring(1)
        : trimmed;
  }
}
