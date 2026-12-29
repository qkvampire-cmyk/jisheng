import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'l10n/i18n.dart';
import 'l10n/lang_provider.dart';
import 'providers/travel_expense_provider.dart';
import 'providers/poker_provider.dart';
import 'providers/exchange_provider.dart';
import 'providers/table_timer_provider.dart';
import 'providers/volatility_provider.dart';
import 'providers/bankroll_provider.dart';
import 'providers/hand_history_provider.dart';
import 'providers/privacy_provider.dart';
import 'pages/record_list_page.dart';
import 'pages/stats_page.dart';
import 'pages/settings_page.dart';
import 'pages/volatility_page.dart';
import 'pages/record_edit_page.dart';
import 'theme/app_colors.dart';
import 'widgets/app_appbar.dart';

void main() {
  runApp(const PokerTrackerApp());
}

class PokerTrackerApp extends StatelessWidget {
  const PokerTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => PokerProvider()..init(),
        ),
        ChangeNotifierProvider(
          create: (_) => ExchangeProvider()..loadRecords(),
        ),
        ChangeNotifierProvider(
          create: (_) => TableTimerProvider()..init(),
        ),
        ChangeNotifierProvider(
          create: (_) => VolatilityProvider()..init(),
        ),
        ChangeNotifierProvider(
          create: (_) => BankrollProvider()..init(),
        ),
        ChangeNotifierProvider(
          create: (_) => HandHistoryProvider()..load(),
        ),
        ChangeNotifierProvider(create: (_) => PrivacyProvider()),
        ChangeNotifierProvider(create: (_) => TravelExpenseProvider()),
        ChangeNotifierProvider(create: (_) => LangProvider()..init()),
      ],
      child: Consumer<LangProvider>(
        builder: (context, lang, _) => MaterialApp(
          title: '积胜',
          debugShowCheckedModeBanner: false,
          locale: Locale(lang.lang),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: AppColors.seed,
              brightness: Brightness.light,
            ).copyWith(
              primary: AppColors.seed,
              onPrimary: Colors.white,
              primaryContainer: AppColors.seed,
              onPrimaryContainer: Colors.white,
              secondaryContainer: const Color(0xFFE3EBE2),
              onSecondaryContainer: AppColors.seed,
            ),
            scaffoldBackgroundColor: AppColors.pageBg,
            appBarTheme: AppBarTheme(
              backgroundColor: AppColors.barTop,
              foregroundColor: AppColors.barText,
              elevation: 0,
              centerTitle: true,
            ),
            cardTheme: CardThemeData(
              color: Colors.white,
              elevation: 1,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            inputDecorationTheme: InputDecorationTheme(
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            ),
          ),
          home: const MainPage(),
        ),
      ),
    );
  }
}

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    context.watch<LangProvider>(); // 语言切换时整页重建（tr() 文案即时刷新）
    final pages = [
      const RecordListPage(),
      const StatsPage(),
      const VolatilityPage(),
      const SettingsPage(),
    ];
    final hidden = context.watch<PrivacyProvider>().hidden;
    final showMaskToggle = _currentIndex <= 2;
    return Scaffold(
      appBar: AppAppBar(
        title: _getAppBarTitle(),
        centerTitle: false,
        actions: !showMaskToggle
            ? null
            : [
                if (hidden)
                  Center(
                    child: Padding(
                      padding: EdgeInsets.only(right: 2),
                      child: Text(
                        tr('已隐藏'),
                        style: TextStyle(fontSize: 12, color: AppColors.seed),
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: hidden ? tr('显示金额') : tr('隐藏金额'),
                  icon: Icon(
                    hidden
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 21,
                    color: hidden ? AppColors.seed : AppColors.barText,
                  ),
                  onPressed: () => context.read<PrivacyProvider>().toggle(),
                ),
              ],
      ),
      body: pages[_currentIndex],
      floatingActionButton: _currentIndex == 0
          ? SizedBox(
              width: 46,
              height: 46,
              child: FloatingActionButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const RecordEditPage(),
                    ),
                  );
                },
                child: const Icon(Icons.add),
              ),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) => setState(() => _currentIndex = index),
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: tr('账单'),
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart),
            label: tr('统计'),
          ),
          NavigationDestination(
            icon: Icon(Icons.waves_outlined),
            selectedIcon: Icon(Icons.waves),
            label: tr('波动'),
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: tr('设置'),
          ),
        ],
      ),
    );
  }

  String _getAppBarTitle() {
    switch (_currentIndex) {
      case 0:
        return tr('账单列表');
      case 1:
        return tr('数据统计');
      case 2:
        return tr('波动分析');
      case 3:
        return tr('设置');
      default:
        return '积胜';
    }
  }
}
