import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wineguard/data/datasources/provisioning_datasource.dart';

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('wg_prov_test_');
  });

  tearDown(() async {
    if (tempRoot.existsSync()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('resolves macOS bundled Helpers binary, upgrades on hash mismatch, and writes PATH idempotently', () async {
    final homeDir = Directory(p.join(tempRoot.path, 'home'))..createSync();
    final appExe = p.join(
      tempRoot.path,
      'Wineguard.app',
      'Contents',
      'MacOS',
      'Wineguard',
    );
    final helpersBin = File(
      p.join(tempRoot.path, 'Wineguard.app', 'Contents', 'Helpers', 'wineguard'),
    )..createSync(recursive: true);
    await helpersBin.writeAsString('binary-v1');

    final zshrc = File(p.join(homeDir.path, '.zshrc'))
      ..writeAsStringSync('# existing user zshrc\nexport FOO=1\n');
    final symlinkDir = Directory(p.join(tempRoot.path, 'usr_local_bin'))
      ..createSync();
    final symlinkPath = p.join(symlinkDir.path, 'wineguard');

    final invoked = <String>[];
    final provisioner = ProvisioningDataSource(
      resolvedExecutable: appExe,
      workingDirectory: tempRoot.path,
      environment: <String, String>{'HOME': homeDir.path},
      isMacOS: true,
      isWindows: false,
      isLinux: false,
      macSymlinkPath: symlinkPath,
      commandRunner: (exe, args) async {
        invoked.add('$exe ${args.join(' ')}');
        if (args.contains('--version')) {
          return const ProvisionCommandResult(
            exitCode: 0,
            stdout: 'wineguard version 2.0.0\n',
            stderr: '',
          );
        }
        return const ProvisionCommandResult(exitCode: 0, stdout: '', stderr: '');
      },
    );

    final res1 = await provisioner.ensureProvisioned();
    expect(res1.isReady, isTrue);
    expect(res1.updated, isTrue);
    expect(res1.usingDevelopmentFallback, isFalse);
    expect(res1.pathConfigured, isTrue);
    expect(res1.symlinkCreated, isTrue);
    expect(res1.cliVersion, 'wineguard version 2.0.0');
    expect(File(res1.binaryPath).readAsStringSync(), 'binary-v1');
    expect(invoked.any((c) => c.startsWith('chmod 0755')), isTrue);
    expect(invoked.any((c) => c.startsWith('codesign --force --sign -')), isTrue);
    expect(Link(symlinkPath).targetSync(), res1.binaryPath);

    // Running again with unchanged hash should be a no-op update and keep single PATH block.
    invoked.clear();
    final res2 = await provisioner.ensureProvisioned();
    expect(res2.updated, isFalse);
    expect(invoked.any((c) => c.startsWith('codesign')), isFalse);
    final zshContent = zshrc.readAsStringSync();
    expect('# >>> wineguard cli >>>'.allMatches(zshContent).length, 1);

    // Upgrading bundled CLI binary should trigger atomic replacement.
    await helpersBin.writeAsString('binary-v2-upgraded');
    final res3 = await provisioner.ensureProvisioned();
    expect(res3.updated, isTrue);
    expect(File(res3.binaryPath).readAsStringSync(), 'binary-v2-upgraded');
  });

  test('provisions Windows bundle bin/wineguard.exe and configures HKCU Path idempotently', () async {
    final homeDir = Directory(p.join(tempRoot.path, 'winhome'))..createSync();
    final localAppData = p.join(homeDir.path, 'AppData', 'Local');
    final exePath = p.join(tempRoot.path, 'WinBundle', 'wineguard_desktop.exe');
    final bundledCli = File(
      p.join(tempRoot.path, 'WinBundle', 'bin', 'wineguard.exe'),
    )..createSync(recursive: true);
    await bundledCli.writeAsBytes(<int>[1, 2, 3, 4]);

    var regPathValue = r'C:\Windows\System32';
    var regAddCount = 0;

    final provisioner = ProvisioningDataSource(
      resolvedExecutable: exePath,
      workingDirectory: tempRoot.path,
      environment: <String, String>{
        'USERPROFILE': homeDir.path,
        'LOCALAPPDATA': localAppData,
      },
      isMacOS: false,
      isWindows: true,
      isLinux: false,
      commandRunner: (exe, args) async {
        if (exe == 'reg' && args.isNotEmpty && args.first == 'query') {
          return ProvisionCommandResult(
            exitCode: 0,
            stdout: 'HKEY_CURRENT_USER\\Environment\n    Path    REG_EXPAND_SZ    $regPathValue\n',
            stderr: '',
          );
        }
        if (exe == 'reg' && args.isNotEmpty && args.first == 'add') {
          regAddCount++;
          final dIdx = args.indexOf('/d');
          regPathValue = args[dIdx + 1];
          return const ProvisionCommandResult(exitCode: 0, stdout: '', stderr: '');
        }
        if (args.contains('--version')) {
          return const ProvisionCommandResult(exitCode: 0, stdout: 'wineguard 2.0.0', stderr: '');
        }
        return const ProvisionCommandResult(exitCode: 0, stdout: '', stderr: '');
      },
    );

    final first = await provisioner.ensureProvisioned();
    expect(first.updated, isTrue);
    expect(first.pathConfigured, isTrue);
    expect(regAddCount, 1);
    expect(
      regPathValue.toLowerCase(),
      contains(p.join(localAppData, 'Wineguard', 'bin').toLowerCase()),
    );

    final second = await provisioner.ensureProvisioned();
    expect(second.updated, isFalse);
    expect(regAddCount, 1);
  });

  test('falls back cleanly to dev binary ../cli/wineguard during flutter run', () async {
    final repoDir = Directory(p.join(tempRoot.path, 'workspace'))..createSync();
    final appDir = Directory(p.join(repoDir.path, 'application'))..createSync();
    final devBin = File(p.join(repoDir.path, 'cli', 'wineguard'))
      ..createSync(recursive: true);
    await devBin.writeAsString('dev-build');

    final provisioner = ProvisioningDataSource(
      resolvedExecutable: p.join(appDir.path, 'build', 'linux', 'wineguard'),
      workingDirectory: appDir.path,
      environment: <String, String>{'HOME': p.join(tempRoot.path, 'h')},
      isMacOS: false,
      isWindows: false,
      isLinux: true,
      macSymlinkPath: p.join(tempRoot.path, 'nonexistent_dir', 'wineguard'),
      commandRunner: (_, _) async =>
          const ProvisionCommandResult(exitCode: 0, stdout: '', stderr: ''),
    );

    final resolved = provisioner.resolveBundledSource();
    expect(resolved.path, p.normalize(devBin.path));
    expect(resolved.isDevFallback, isTrue);
  });
}
