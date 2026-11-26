part of 'main.dart';

const lime = Color(0xFFD7F279),
    muted = Color(0xFF6F7F76),
    line = Color(0xFFE2E8DF);

ThemeData integrityTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'Manrope',
    colorScheme: ColorScheme.fromSeed(seedColor: green).copyWith(
      primary: green,
      onPrimary: Colors.white,
      secondary: lime,
      surface: Colors.white,
      onSurface: ink,
      outline: line,
    ),
  );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: const BorderSide(color: line),
  );
  return base.copyWith(
    scaffoldBackgroundColor: cream,
    textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    appBarTheme: const AppBarTheme(
      backgroundColor: cream,
      foregroundColor: ink,
      centerTitle: false,
      scrolledUnderElevation: 0,
      elevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'Manrope',
        color: ink,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      labelStyle: const TextStyle(color: muted, fontSize: 13),
      floatingLabelStyle: const TextStyle(
        color: green,
        fontWeight: FontWeight.w700,
      ),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: green, width: 1.5),
      ),
      errorBorder: border.copyWith(
        borderSide: const BorderSide(color: Color(0xFFB44236)),
      ),
      prefixIconColor: muted,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: line),
      ),
    ),
    dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 24),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(
          fontFamily: 'Manrope',
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: green,
        minimumSize: const Size(44, 44),
        side: const BorderSide(color: line),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(
          fontFamily: 'Manrope',
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ink,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

class IconWell extends StatelessWidget {
  final IconData icon;
  final Color color, background;
  final double size;
  const IconWell(
    this.icon, {
    super.key,
    this.color = green,
    this.background = cream,
    this.size = 42,
  });
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(size * .30),
    ),
    child: Icon(icon, size: size * .48, color: color),
  );
}

class StatusPill extends StatelessWidget {
  final String text;
  final bool warning;
  const StatusPill(this.text, {super.key, this.warning = false});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: warning ? const Color(0xFFFFF0DD) : const Color(0xFFEDF4DF),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        color: warning ? const Color(0xFF9D6120) : green,
      ),
    ),
  );
}

class BusinessNavigation extends StatelessWidget {
  final int selected;
  final bool agent;
  final ValueChanged<int> onSelected;
  const BusinessNavigation({
    super.key,
    required this.selected,
    this.agent = false,
    required this.onSelected,
  });
  @override
  Widget build(BuildContext context) {
    final labels = [
      'Home',
      'Stock',
      'Sell',
      agent ? 'Activity' : 'Agents',
      'More',
    ];
    const icons = [
      Icons.grid_view_rounded,
      Icons.inventory_2_outlined,
      Icons.add_rounded,
      Icons.groups_outlined,
      Icons.menu_rounded,
    ];
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 7),
          child: Row(
            children: List.generate(
              5,
              (i) => Expanded(
                child: Semantics(
                  selected: selected == i,
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => onSelected(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: i == 2 ? 52 : 44,
                            height: 38,
                            decoration: BoxDecoration(
                              color: i == 2
                                  ? green
                                  : selected == i
                                  ? const Color(0xFFEDF4DF)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(
                              icons[i],
                              color: i == 2
                                  ? lime
                                  : selected == i
                                  ? green
                                  : muted,
                              size: i == 2 ? 28 : 21,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            labels[i],
                            style: TextStyle(
                              fontSize: 10,
                              color: selected == i ? green : muted,
                              fontWeight: selected == i
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SalesHero extends StatelessWidget {
  final int revenue, profit, units;
  final String profitLabel;
  const SalesHero({
    super.key,
    required this.revenue,
    required this.profit,
    this.profitLabel = 'Net profit',
    required this.units,
  });
  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: green,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Stack(
      children: [
        Positioned(
          right: -45,
          top: -65,
          child: Container(
            width: 210,
            height: 210,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: .07),
                width: 28,
              ),
            ),
          ),
        ),
        Positioned(
          right: 50,
          bottom: -60,
          child: Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: .035),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.trending_up_rounded, size: 17, color: lime),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      "TODAY'S NET SALES",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Color(0xFFD5E3D7),
                        fontSize: 10,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Text(
                fmt(revenue),
                style: const TextStyle(
                  color: lime,
                  fontSize: 32,
                  height: 1.2,
                  letterSpacing: -1,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 20),
              const Divider(color: Color(0xFF3C5E4E), height: 1),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _detail(profitLabel, fmt(profit))),
                  const SizedBox(width: 12),
                  _detail('Units sold', '$units'),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget _detail(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: Color(0xFFB9CDBD), fontSize: 11),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class QuickTile extends StatelessWidget {
  final String title;
  final IconData icon;
  final VoidCallback? onTap;
  const QuickTile(this.title, this.icon, this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: line),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 3),
        child: Column(
          children: [
            Icon(icon, size: 23, color: green),
            const SizedBox(height: 9),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    ),
  );
}

class DashedRule extends StatelessWidget {
  const DashedRule({super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: LayoutBuilder(
      builder: (c, b) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(
          (b.maxWidth / 9).floor(),
          (_) => const SizedBox(
            width: 4,
            height: 1,
            child: ColoredBox(color: line),
          ),
        ),
      ),
    ),
  );
}
