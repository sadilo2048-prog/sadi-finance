import 'package:flutter/material.dart';
import 'package:shamsi_date/shamsi_date.dart';

void main() => runApp(const SadiFinanceApp());

const Color gold = Color(0xFFD6AD55);
const Color bg = Color(0xFF101010);
const Color panel = Color(0xFF1B1B1B);
const Color muted = Color(0xFF9B9B9B);

class SadiFinanceApp extends StatelessWidget {
  const SadiFinanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sadi Finance',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: const ColorScheme.dark(
          primary: gold,
          secondary: gold,
          surface: panel,
        ),
        fontFamily: 'Roboto',
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          backgroundColor: bg,
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: false,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: panel,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int index = 0;
  final pages = const [
    DashboardPage(),
    PlaceholderPage(title: 'اقساط', icon: Icons.event_note_rounded),
    PlaceholderPage(title: 'بدهی‌ها', icon: Icons.account_balance_wallet_rounded),
    PlaceholderPage(title: 'گزارش‌ها', icon: Icons.insights_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: SafeArea(child: pages[index]),
        bottomNavigationBar: NavigationBar(
          backgroundColor: panel,
          indicatorColor: gold.withOpacity(.16),
          selectedIndex: index,
          onDestinationSelected: (value) => setState(() => index = value),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.grid_view_rounded), label: 'خانه'),
            NavigationDestination(icon: Icon(Icons.event_note_rounded), label: 'اقساط'),
            NavigationDestination(icon: Icon(Icons.wallet_rounded), label: 'بدهی‌ها'),
            NavigationDestination(icon: Icon(Icons.bar_chart_rounded), label: 'گزارش'),
          ],
        ),
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  String get today {
    final d = Jalali.now();
    return '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: gold.withOpacity(.13),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: gold.withOpacity(.45)),
              ),
              child: const Icon(Icons.account_balance_wallet_rounded, color: gold, size: 25),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('SADI FINANCE', style: TextStyle(color: gold, fontSize: 12, letterSpacing: 2, fontWeight: FontWeight.w700)),
                  SizedBox(height: 3),
                  Text('مدیریت هوشمند مالی', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            IconButton(
              onPressed: () {},
              icon: const Icon(Icons.notifications_none_rounded, color: gold),
              tooltip: 'اعلان‌ها',
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text('امروز  $today', style: const TextStyle(color: muted, fontSize: 13)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xFF3B301C), Color(0xFF201B12), Color(0xFF191919)],
            ),
            border: Border.all(color: gold.withOpacity(.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('مجموع مانده بدهی', style: TextStyle(color: Color(0xFFD6C7A5), fontSize: 14)),
              const SizedBox(height: 12),
              const Text('۰ تومان', style: TextStyle(color: gold, fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 18),
              Row(
                children: [
                  _miniStat('اقساط این ماه', '۰'),
                  const SizedBox(width: 24),
                  _miniStat('پرداخت‌شده', '۰'),
                  const SizedBox(width: 24),
                  _miniStat('عقب‌افتاده', '۰'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('دسترسی سریع', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            TextButton(onPressed: () {}, child: const Text('مشاهده همه', style: TextStyle(color: gold))),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _actionCard(context, Icons.add_card_rounded, 'ثبت قسط'),
            const SizedBox(width: 12),
            _actionCard(context, Icons.add_rounded, 'ثبت بدهی'),
            const SizedBox(width: 12),
            _actionCard(context, Icons.payments_rounded, 'ثبت پرداخت'),
          ],
        ),
        const SizedBox(height: 24),
        const Text('سررسیدهای پیش‌رو', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(18)),
          child: const Row(
            children: [
              Icon(Icons.event_available_rounded, color: gold, size: 25),
              SizedBox(width: 12),
              Expanded(child: Text('هنوز قسطی ثبت نشده است', style: TextStyle(color: muted))),
              Icon(Icons.chevron_left_rounded, color: muted),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const Row(
          children: [
            Icon(Icons.cloud_done_outlined, color: gold, size: 19),
            SizedBox(width: 8),
            Text('ذخیره‌سازی محلی فعال', style: TextStyle(color: muted, fontSize: 12)),
          ],
        ),
      ],
    );
  }

  Widget _miniStat(String title, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(title, style: const TextStyle(color: Color(0xFFB8AA8B), fontSize: 10)),
      ],
    ),
  );

  Widget _actionCard(BuildContext context, IconData icon, String title) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 17, horizontal: 5),
      decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(17), border: Border.all(color: Colors.white.withOpacity(.05))),
      child: Column(
        children: [
          Icon(icon, color: gold, size: 25),
          const SizedBox(height: 9),
          Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    ),
  );
}

class PlaceholderPage extends StatelessWidget {
  final String title;
  final IconData icon;
  const PlaceholderPage({super.key, required this.title, required this.icon});

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: gold, size: 48),
        const SizedBox(height: 12),
        Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('این بخش در مرحله بعدی تکمیل می‌شود', style: TextStyle(color: muted)),
      ],
    ),
  );
}
