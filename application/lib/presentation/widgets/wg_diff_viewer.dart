import 'package:flutter/widgets.dart';

import '../../core/theme/wg_tokens.dart';
import 'wg_input.dart';

class ParsedDiffHunk {
  const ParsedDiffHunk({
    required this.index,
    required this.filePath,
    required this.header,
    required this.lines,
  });

  final int index;
  final String filePath;
  final String header;
  final List<ParsedDiffLine> lines;
}

enum DiffLineKind { context, added, deleted, meta }

class ParsedDiffLine {
  const ParsedDiffLine({
    required this.kind,
    required this.text,
    this.oldLine,
    this.newLine,
  });

  final DiffLineKind kind;
  final String text;
  final int? oldLine;
  final int? newLine;
}

class ParsedDiffFile {
  const ParsedDiffFile({required this.filePath, required this.hunks});

  final String filePath;
  final List<ParsedDiffHunk> hunks;
}

List<ParsedDiffFile> parseUnifiedDiff(String rawDiff) {
  final files = <ParsedDiffFile>[];
  var currentFile = 'patch';
  final currentHunks = <ParsedDiffHunk>[];
  String? hunkHeader;
  var hunkLines = <ParsedDiffLine>[];
  var oldCursor = 0;
  var newCursor = 0;
  var hunkCounter = 0;

  void flushHunk() {
    if (hunkHeader != null || hunkLines.isNotEmpty) {
      currentHunks.add(
        ParsedDiffHunk(
          index: hunkCounter++,
          filePath: currentFile,
          header: hunkHeader ?? '@@ @@',
          lines: hunkLines,
        ),
      );
      hunkHeader = null;
      hunkLines = <ParsedDiffLine>[];
    }
  }

  void flushFile() {
    flushHunk();
    if (currentHunks.isNotEmpty) {
      files.add(
        ParsedDiffFile(
          filePath: currentFile,
          hunks: List<ParsedDiffHunk>.from(currentHunks),
        ),
      );
      currentHunks.clear();
    }
  }

  final hunkRe = RegExp(r'^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@');
  for (final rawLine in rawDiff.split('\n')) {
    if (rawLine.startsWith('diff --git ')) {
      flushFile();
      final parts = rawLine.split(' ');
      if (parts.length >= 4) {
        final rhs = parts.last;
        currentFile = rhs.startsWith('b/') ? rhs.substring(2) : rhs;
      }
      continue;
    }
    if (rawLine.startsWith('+++ ')) {
      final rhs = rawLine.substring(4).trim();
      if (rhs != '/dev/null') {
        currentFile = rhs.startsWith('b/') ? rhs.substring(2) : rhs;
      }
      continue;
    }
    if (rawLine.startsWith('--- ') ||
        rawLine.startsWith('index ') ||
        rawLine.startsWith('new file') ||
        rawLine.startsWith('deleted file')) {
      continue;
    }
    final hunkMatch = hunkRe.firstMatch(rawLine);
    if (hunkMatch != null) {
      flushHunk();
      hunkHeader = rawLine;
      oldCursor = int.tryParse(hunkMatch.group(1)!) ?? 1;
      newCursor = int.tryParse(hunkMatch.group(2)!) ?? 1;
      continue;
    }
    if (hunkHeader != null) {
      if (rawLine.startsWith('+')) {
        hunkLines.add(
          ParsedDiffLine(
            kind: DiffLineKind.added,
            text: rawLine.substring(1),
            newLine: newCursor++,
          ),
        );
      } else if (rawLine.startsWith('-')) {
        hunkLines.add(
          ParsedDiffLine(
            kind: DiffLineKind.deleted,
            text: rawLine.substring(1),
            oldLine: oldCursor++,
          ),
        );
      } else {
        final content = rawLine.startsWith(' ') ? rawLine.substring(1) : rawLine;
        hunkLines.add(
          ParsedDiffLine(
            kind: DiffLineKind.context,
            text: content,
            oldLine: oldCursor++,
            newLine: newCursor++,
          ),
        );
      }
    }
  }

  flushFile();
  return files;
}

class WgDiffViewer extends StatelessWidget {
  const WgDiffViewer({
    super.key,
    required this.rawDiff,
    this.sideBySide = false,
    this.selectableHunks = false,
    this.selectedHunkIndexes = const <int>{},
    this.onToggleHunk,
    this.skippedFiles = const <String>{},
    this.onToggleSkipFile,
  });

  final String rawDiff;
  final bool sideBySide;
  final bool selectableHunks;
  final Set<int> selectedHunkIndexes;
  final void Function(int hunkIndex, bool selected)? onToggleHunk;
  final Set<String> skippedFiles;
  final void Function(String filePath, bool skipped)? onToggleSkipFile;

  @override
  Widget build(BuildContext context) {
    final files = parseUnifiedDiff(rawDiff);
    if (files.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: WgColors.surfaceDeep,
          borderRadius: BorderRadius.circular(WgRadius.md),
          border: Border.all(color: WgColors.border, width: 1),
        ),
        child: WgSelectableText(
          rawDiff.trim().isEmpty
              ? 'No diff content recorded for this step.'
              : rawDiff,
          style: WgText.codeMuted,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: files.map((file) {
        final isSkipped = skippedFiles.contains(file.filePath);
        return Padding(
          padding: const EdgeInsets.only(bottom: WgSpace.md),
          child: Container(
            decoration: BoxDecoration(
              color: WgColors.surfaceDeep,
              borderRadius: BorderRadius.circular(WgRadius.md),
              border: Border.all(color: WgColors.border, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: const BoxDecoration(
                    color: WgColors.surface,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(WgRadius.md),
                    ),
                    border: Border(
                      bottom: BorderSide(color: WgColors.border, width: 1),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          file.filePath,
                          style: WgText.mono(
                            size: 12,
                            weight: FontWeight.w600,
                            color: WgColors.textPrimary,
                          ),
                        ),
                      ),
                      if (onToggleSkipFile != null)
                        WgCheckbox(
                          value: !isSkipped,
                          label: 'Include in undo/rewind',
                          onChanged: (inc) => onToggleSkipFile!(file.filePath, !inc),
                        ),
                    ],
                  ),
                ),
                ...file.hunks.map((hunk) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        color: WgColors.cyanBg,
                        child: Row(
                          children: <Widget>[
                            if (selectableHunks && onToggleHunk != null) ...<Widget>[
                              WgCheckbox(
                                value: selectedHunkIndexes.contains(hunk.index),
                                onChanged: (v) => onToggleHunk!(hunk.index, v),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                hunk.header,
                                style: WgText.mono(size: 11.5, color: WgColors.cyan),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (sideBySide)
                        _SideBySideHunk(lines: hunk.lines)
                      else
                        _UnifiedHunk(lines: hunk.lines),
                    ],
                  );
                }),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _UnifiedHunk extends StatelessWidget {
  const _UnifiedHunk({required this.lines});

  final List<ParsedDiffLine> lines;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: lines.map((line) {
        final Color bg;
        final Color fg;
        final String prefix;
        switch (line.kind) {
          case DiffLineKind.added:
            bg = const Color(0x1622C55E);
            fg = WgColors.green;
            prefix = '+';
            break;
          case DiffLineKind.deleted:
            bg = const Color(0x16EF4444);
            fg = WgColors.red;
            prefix = '-';
            break;
          case DiffLineKind.context:
          case DiffLineKind.meta:
            bg = const Color(0x00000000);
            fg = WgColors.textSecondary;
            prefix = ' ';
            break;
        }
        return Container(
          color: bg,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 38,
                child: Text(
                  line.oldLine?.toString() ?? '',
                  textAlign: TextAlign.right,
                  style: WgText.codeMuted.copyWith(fontSize: 11),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 38,
                child: Text(
                  line.newLine?.toString() ?? '',
                  textAlign: TextAlign.right,
                  style: WgText.codeMuted.copyWith(fontSize: 11),
                ),
              ),
              const SizedBox(width: 10),
              Text(prefix, style: WgText.mono(size: 12, color: fg)),
              const SizedBox(width: 6),
              Expanded(
                child: WgSelectableText(
                  line.text,
                  maxLines: 1,
                  style: WgText.mono(
                    size: 12,
                    color: line.kind == DiffLineKind.context
                        ? WgColors.textSecondary
                        : WgColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _SideBySideHunk extends StatelessWidget {
  const _SideBySideHunk({required this.lines});

  final List<ParsedDiffLine> lines;

  @override
  Widget build(BuildContext context) {
    final pairs = <(ParsedDiffLine?, ParsedDiffLine?)>[];
    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      if (line.kind == DiffLineKind.context || line.kind == DiffLineKind.meta) {
        pairs.add((line, line));
        i++;
      } else if (line.kind == DiffLineKind.deleted) {
        if (i + 1 < lines.length && lines[i + 1].kind == DiffLineKind.added) {
          pairs.add((line, lines[i + 1]));
          i += 2;
        } else {
          pairs.add((line, null));
          i++;
        }
      } else {
        pairs.add((null, line));
        i++;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: pairs.map((pair) {
        final left = pair.$1;
        final right = pair.$2;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: _SideCell(
                  lineNo: left?.oldLine,
                  text: left?.text ?? '',
                  bg: left?.kind == DiffLineKind.deleted
                      ? const Color(0x16EF4444)
                      : left == null
                          ? WgColors.canvas
                          : const Color(0x00000000),
                  prefixColor: WgColors.red,
                  prefix: left?.kind == DiffLineKind.deleted ? '-' : ' ',
                ),
              ),
              Container(width: 1, color: WgColors.border),
              Expanded(
                child: _SideCell(
                  lineNo: right?.newLine,
                  text: right?.text ?? '',
                  bg: right?.kind == DiffLineKind.added
                      ? const Color(0x1622C55E)
                      : right == null
                          ? WgColors.canvas
                          : const Color(0x00000000),
                  prefixColor: WgColors.green,
                  prefix: right?.kind == DiffLineKind.added ? '+' : ' ',
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _SideCell extends StatelessWidget {
  const _SideCell({
    required this.lineNo,
    required this.text,
    required this.bg,
    required this.prefixColor,
    required this.prefix,
  });

  final int? lineNo;
  final String text;
  final Color bg;
  final Color prefixColor;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 34,
            child: Text(
              lineNo?.toString() ?? '',
              textAlign: TextAlign.right,
              style: WgText.codeMuted.copyWith(fontSize: 11),
            ),
          ),
          const SizedBox(width: 6),
          Text(prefix, style: WgText.mono(size: 11.5, color: prefixColor)),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              text,
              style: WgText.mono(size: 11.5, color: WgColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
