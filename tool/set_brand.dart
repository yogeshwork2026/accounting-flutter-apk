// round 145: switch the app between the two brands before a build.
//   dart run tool/set_brand.dart accounting     → "Accounting" name + old logo
//   dart run tool/set_brand.dart smartvyapari   → "SmartVyapari" name + new logo
// Copies every file of brands/<brand>/ over the project (Android icons / splash / name, Windows icon / exe details /
// window title, Linux title, the in-app logo and lib/core/brand.dart). Then build as usual:
//   flutter build apk --release      or      flutter build windows --release
// The code, the package id and the .exe name are the same for both, so either one installs over the other.
import 'dart:io';

void main(List<String> args) {
  const brands = ['accounting', 'smartvyapari'];
  final b = args.isEmpty ? '' : args.first.toLowerCase().trim();
  if (!brands.contains(b)) {
    stderr.writeln('Usage: dart run tool/set_brand.dart <${brands.join('|')}>');
    if (File('lib/core/brand.dart').existsSync()) {
      final m = RegExp(r"id = '(\w+)'").firstMatch(File('lib/core/brand.dart').readAsStringSync());
      stderr.writeln('Current brand: ${m?.group(1) ?? '?'}');
    }
    exit(64);
  }
  final src = Directory('brands/$b');
  if (!src.existsSync()) {
    stderr.writeln('brands/$b not found – run this from the project folder (where pubspec.yaml is).');
    exit(66);
  }
  // Files that one brand has and the other has not (the SmartVyapari monochrome icon) are removed first.
  final own = <String>{};
  for (final o in brands) {
    for (final f in Directory('brands/$o').listSync(recursive: true).whereType<File>()) {
      own.add(f.path.substring('brands/$o/'.length).replaceAll('\\', '/'));
    }
  }
  final mine = src.listSync(recursive: true).whereType<File>().map((f) => f.path.substring(src.path.length + 1).replaceAll('\\', '/')).toSet();
  for (final rel in own.difference(mine)) {
    final f = File(rel);
    if (f.existsSync()) f.deleteSync();
  }
  for (final rel in mine) {
    final to = File(rel);
    to.parent.createSync(recursive: true);
    File('brands/$b/$rel').copySync(to.path);
  }
  stdout.writeln('Brand set to $b (${mine.length} files). Now: flutter build apk --release / flutter build windows --release');
}
