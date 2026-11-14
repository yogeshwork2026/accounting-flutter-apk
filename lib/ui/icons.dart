import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hugeicons/hugeicons.dart';
import 'huge_map.dart';
import 'icon_data.dart';
import 'theme.dart';

/// The app's icons by name. Round 30: drawn from the HugeIcons package (see huge_map.dart).
class Ic extends StatelessWidget {
  final String name;
  final double size;
  final Color? color;
  final double stroke;
  const Ic(this.name, {super.key, this.size = 18, this.color, this.stroke = 1.75}); // round 22: thinner outline, as in the reference screens

  @override
  Widget build(BuildContext context) {
    final col = color ?? IconTheme.of(context).color ?? C.tx;
    // round 30: every icon comes from HugeIcons (stroke rounded); the old SVG set is only a fallback for a name with no match
    final h = kHuge[name];
    if (h != null) return HugeIcon(icon: h, color: col, size: size, strokeWidth: stroke);
    final body = kIconSvg[name] ?? kIconSvg['FileText']!;
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="$stroke" stroke-linecap="round" stroke-linejoin="round">$body</svg>',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(col, BlendMode.srcIn),
    );
  }
}

// title → [icon, tint], so every card / modal gets a meaningful icon automatically (ui.jsx iconFor)
final _rules = <List<dynamic>>[
  [RegExp(r'low stock', caseSensitive: false), 'AlertTriangle', 'rose'],
  [RegExp(r'challan report|summary|report|aging', caseSensitive: false), 'BarChart3', 'purple'],
  [RegExp(r'challan|dispatch', caseSensitive: false), 'Receipt', 'blue'],
  [RegExp(r'quotation', caseSensitive: false), 'FileText', 'teal'],
  [RegExp(r'ledger', caseSensitive: false), 'BookMarked', 'purple'],
  [RegExp(r'day book', caseSensitive: false), 'BookOpen', 'purple'],
  [RegExp(r'journal|entry', caseSensitive: false), 'Send', 'blue'],
  [RegExp(r'purchase', caseSensitive: false), 'ShoppingCart', 'amber'],
  [RegExp(r'supplier|pay supplier', caseSensitive: false), 'Truck', 'amber'],
  [RegExp(r'receive|payment|receipt', caseSensitive: false), 'Wallet', 'green'],
  [RegExp(r'expense', caseSensitive: false), 'TrendingDown', 'rose'],
  [RegExp(r'categor', caseSensitive: false), 'Tag', 'teal'],
  [RegExp(r'opening stock|stock|product', caseSensitive: false), 'Package', 'blue'],
  [RegExp(r'opening|balance', caseSensitive: false), 'Scale', 'purple'],
  [RegExp(r'customer|part', caseSensitive: false), 'Users', 'green'],
  [RegExp(r'user|role|password', caseSensitive: false), 'KeyRound', 'purple'],
  [RegExp(r'backup|restore', caseSensitive: false), 'DatabaseBackup', 'teal'],
  [RegExp(r'company|profile', caseSensitive: false), 'Building', 'blue'],
  [RegExp(r'demo|reset', caseSensitive: false), 'Database', 'amber'],
  [RegExp(r'cash|bank', caseSensitive: false), 'Landmark', 'green'],
  [RegExp(r'register|sales', caseSensitive: false), 'Table', 'blue'],
  [RegExp(r'print', caseSensitive: false), 'Printer', 'blue'],
  [RegExp(r'profit|loss', caseSensitive: false), 'TrendingUp', 'green'],
  [RegExp(r'gst|tax', caseSensitive: false), 'Percent', 'amber'],
];
List<String> iconFor(String t) {
  for (final r in _rules) {
    if ((r[0] as RegExp).hasMatch(t)) return [r[1] as String, r[2] as String];
  }
  return ['FileText', 'blue'];
}
