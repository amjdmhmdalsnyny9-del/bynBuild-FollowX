import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'config.dart';

final ar = ValueNotifier<bool>(true);
String t(String a, String e) => ar.value ? a : e;
SupabaseClient get sb => Supabase.instance.client;
final me = ValueNotifier<Map<String, dynamic>?>(null);
const cBlue = Color(0xFF00B7FF), cPurple = Color(0xFF8B5CF6), cCard = Color(0xFF14141C);

Future<void> refresh() async {
  final u = sb.auth.currentUser;
  if (u == null) {
    me.value = null;
    return;
  }
  try {
    me.value = await sb.from('profiles').select().eq('id', u.id).single();
  } catch (_) {}
}

void toast(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
String err(Object e) => e is PostgrestException
    ? e.message
    : e is AuthException
        ? e.message
        : t('تحقق من اتصال الإنترنت', 'Check your internet connection');

Future<dynamic> rpc(BuildContext c, String fn, [Map<String, dynamic>? p]) async {
  try {
    final r = await sb.rpc(fn, params: p);
    await refresh();
    return r ?? true;
  } catch (e) {
    if (c.mounted) toast(c, err(e));
    return null;
  }
}

Widget tf(TextEditingController c, String l, {bool obscure = false, TextInputType? kt}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(controller: c, obscureText: obscure, keyboardType: kt, decoration: InputDecoration(labelText: l)));

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final ok = !supaUrl.startsWith('PUT');
  if (ok) await Supabase.initialize(url: supaUrl, anonKey: supaKey);
  runApp(ValueListenableBuilder<bool>(
      valueListenable: ar,
      builder: (_, a, __) => MaterialApp(
            debugShowCheckedModeBanner: false,
            title: 'FOLLOWX',
            theme: ThemeData(
                brightness: Brightness.dark,
                useMaterial3: true,
                scaffoldBackgroundColor: Colors.black,
                colorScheme: const ColorScheme.dark(primary: cPurple, secondary: cBlue, surface: cCard),
                appBarTheme: const AppBarTheme(backgroundColor: Colors.black),
                inputDecorationTheme: InputDecorationTheme(filled: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
            builder: (c, w) => Directionality(textDirection: a ? TextDirection.rtl : TextDirection.ltr, child: w!),
            home: ok
                ? const Splash()
                : const Scaffold(body: Center(child: Padding(padding: EdgeInsets.all(24), child: Text('عدّل ملف lib/config.dart وضع رابط Supabase والمفتاح ثم أعد البناء', textAlign: TextAlign.center)))),
          )));
}

class Logo extends StatelessWidget {
  final double s;
  const Logo(this.s, {super.key});
  @override
  Widget build(BuildContext c) => Directionality(
      textDirection: TextDirection.ltr,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('FOLLOW', style: TextStyle(fontSize: s, fontWeight: FontWeight.w900, letterSpacing: 1)),
        ShaderMask(
            shaderCallback: (r) => const LinearGradient(colors: [cPurple, cBlue]).createShader(r),
            child: Text('X', style: TextStyle(fontSize: s * 1.3, fontWeight: FontWeight.w900, color: Colors.white)))
      ]));
}

class Load extends StatefulWidget {
  final Future<dynamic> Function() f;
  final Widget Function(BuildContext, dynamic, VoidCallback) b;
  const Load(this.f, this.b, {super.key});
  @override
  State<Load> createState() => _LoadS();
}

class _LoadS extends State<Load> {
  late Future<dynamic> fut = widget.f();
  void reload() => setState(() => fut = widget.f());
  @override
  Widget build(BuildContext c) => FutureBuilder(
      future: fut,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
        if (s.hasError) {
          return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(err(s.error!)), TextButton(onPressed: reload, child: Text(t('إعادة المحاولة', 'Retry')))]));
        }
        return widget.b(c, s.data, reload);
      });
}

class Splash extends StatefulWidget {
  const Splash({super.key});
  @override
  State<Splash> createState() => _SplashS();
}

class _SplashS extends State<Splash> {
  @override
  void initState() {
    super.initState();
    go();
  }

  Future<void> go() async {
    await Future.delayed(const Duration(milliseconds: 1200));
    final ok = sb.auth.currentSession != null;
    if (ok) await refresh();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ok ? const Shell() : const Login()));
  }

  @override
  Widget build(BuildContext c) => Scaffold(
      body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Logo(40),
        const SizedBox(height: 8),
        const Text('Your Growth. Your Power.', style: TextStyle(color: cBlue)),
        const SizedBox(height: 32),
        const CircularProgressIndicator()
      ])));
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginS();
}

class _LoginS extends State<Login> {
  final u = TextEditingController(), p = TextEditingController();
  bool busy = false;

  Future<void> go() async {
    final n = u.text.trim().toLowerCase();
    if (n.isEmpty || p.text.isEmpty) return toast(context, t('أدخل اسم المستخدم وكلمة المرور', 'Enter username and password'));
    setState(() => busy = true);
    try {
      await sb.auth.signInWithPassword(email: '$n@followx.app', password: p.text);
      await refresh();
      if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const Shell()));
    } on AuthException {
      var ex = true;
      try {
        ex = await sb.rpc('username_exists', params: {'p_u': n}) == true;
      } catch (_) {}
      if (mounted) toast(context, ex ? t('عذراً، تعذّر تسجيل الدخول. تحقق من بياناتك', 'Login failed. Check your details') : t('هذا الحساب غير موجود', 'Account not found'));
    } catch (e) {
      if (mounted) toast(context, err(e));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
      body: Center(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Logo(34),
                const SizedBox(height: 28),
                tf(u, 'Username'),
                tf(p, 'Password', obscure: true),
                SizedBox(width: double.infinity, height: 48, child: FilledButton(onPressed: busy ? null : go, child: busy ? const CircularProgressIndicator() : const Text('Login'))),
                TextButton(onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const Register())), child: const Text('Create Account')),
                TextButton(
                    onPressed: () => showDialog(
                        context: c,
                        builder: (_) => AlertDialog(
                            content: Text(t('الحساب غير مرتبط ببريد إلكتروني، لذلك تواصل مع مالك التطبيق لإعادة تعيين كلمة المرور.', 'Accounts have no email. Contact the app owner to reset your password.')),
                            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))])),
                    child: const Text('Forgot Password')),
              ]))));
}

class Register extends StatefulWidget {
  const Register({super.key});
  @override
  State<Register> createState() => _RegS();
}

class _RegS extends State<Register> {
  final u = TextEditingController(), p = TextEditingController(), inv = TextEditingController();
  bool busy = false;

  Future<void> go() async {
    final n = u.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(n)) return toast(context, t('اسم المستخدم: 3-20 حرفًا إنجليزيًا أو أرقام أو _', 'Username: 3-20 letters, digits or _'));
    if (p.text.length < 6) return toast(context, t('كلمة المرور 6 أحرف على الأقل', 'Password must be at least 6 characters'));
    setState(() => busy = true);
    try {
      final r = await sb.auth.signUp(email: '$n@followx.app', password: p.text, data: {'username': n, 'invite': inv.text.trim()});
      if (r.session == null) {
        if (mounted) toast(context, t('أوقف تأكيد البريد في إعدادات Supabase (Auth > Providers > Email)', 'Disable email confirmation in Supabase Auth settings'));
      } else {
        await refresh();
        if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const Shell()), (_) => false);
        return;
      }
    } on AuthException catch (e) {
      if (mounted) toast(context, e.message.toLowerCase().contains('already') ? t('اسم المستخدم مستخدم', 'Username taken') : e.message);
    } catch (e) {
      if (mounted) toast(context, err(e));
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: AppBar(title: const Text('Create Account')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        tf(u, 'Username'),
        tf(p, 'Password', obscure: true),
        tf(inv, t('كود الدعوة (اسم صديقك) - اختياري', 'Invite code (friend username) - optional')),
        SizedBox(height: 48, child: FilledButton(onPressed: busy ? null : go, child: busy ? const CircularProgressIndicator() : const Text('Register')))
      ]));
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellS();
}

class _ShellS extends State<Shell> {
  int i = 0;
  @override
  Widget build(BuildContext c) => ValueListenableBuilder<bool>(
      valueListenable: ar,
      builder: (_, __, ___) {
        final pages = [Home(), Earn(), Campaigns(), Wallet(), Profile()];
        return Scaffold(
            appBar: AppBar(title: const Logo(20), actions: [
              ValueListenableBuilder(valueListenable: me, builder: (_, m, __) => Padding(padding: const EdgeInsetsDirectional.only(end: 12), child: Chip(label: Text('🪙 ${m?['coins'] ?? 0}'))))
            ]),
            body: pages[i],
            bottomNavigationBar: NavigationBar(selectedIndex: i, onDestinationSelected: (x) => setState(() => i = x), destinations: [
              NavigationDestination(icon: const Icon(Icons.home), label: t('الرئيسية', 'Home')),
              NavigationDestination(icon: const Icon(Icons.bolt), label: t('اربح', 'Earn')),
              NavigationDestination(icon: const Icon(Icons.campaign), label: t('الحملات', 'Campaigns')),
              NavigationDestination(icon: const Icon(Icons.account_balance_wallet), label: t('المحفظة', 'Wallet')),
              NavigationDestination(icon: const Icon(Icons.person), label: t('حسابي', 'Profile')),
            ]));
      });
}

class Home extends StatelessWidget {
  Home({super.key});
  @override
  Widget build(BuildContext c) => Load(() async => await sb.from('announcements').select().order('created_at', ascending: false).limit(5), (c, d, rl) {
        final ann = d as List;
        return RefreshIndicator(
            onRefresh: () async {
              await refresh();
              rl();
            },
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(gradient: const LinearGradient(colors: [cPurple, cBlue]), borderRadius: BorderRadius.circular(20)),
                  child: ValueListenableBuilder(
                      valueListenable: me,
                      builder: (_, m, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('@${m?['username'] ?? ''}', style: const TextStyle(fontSize: 16)),
                            Text('🪙 ${m?['coins'] ?? 0}', style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w900)),
                          ]))),
              const SizedBox(height: 12),
              FilledButton.icon(
                  onPressed: () async {
                    final r = await rpc(c, 'claim_daily');
                    if (r != null && c.mounted) toast(c, t('+3 عملات مكافأة اليوم 🎉', '+3 coins daily reward 🎉'));
                  },
                  icon: const Icon(Icons.card_giftcard),
                  label: Text(t('مكافأة تسجيل الدخول اليومي', 'Daily login reward'))),
              ListTile(leading: const Icon(Icons.confirmation_number, color: cBlue), title: Text(t('أكواد الهدايا', 'Promo codes')), onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const Promo()))),
              ListTile(
                  leading: const Icon(Icons.group_add, color: cBlue),
                  title: Text(t('ادعُ صديقًا واربح 50 عملة', 'Invite a friend, earn 50 coins')),
                  subtitle: Text(t('كود دعوتك: اسم مستخدمك (اضغط للنسخ)', 'Your invite code is your username (tap to copy)')),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: '${me.value?['username'] ?? ''}'));
                    toast(c, t('تم النسخ', 'Copied'));
                  }),
              if (ann.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(t('إعلانات', 'Announcements'), style: const TextStyle(fontWeight: FontWeight.bold))),
              for (final a in ann) Card(color: cCard, child: ListTile(leading: const Icon(Icons.notifications, color: cPurple), title: Text('${(a as Map)['body']}'))),
            ]));
      });
}

class Earn extends StatelessWidget {
  Earn({super.key});
  @override
  Widget build(BuildContext c) => Load(() async => await sb.rpc('open_tasks'), (c, d, rl) {
        final l = d as List;
        return RefreshIndicator(
            onRefresh: () async => rl(),
            child: ListView(padding: const EdgeInsets.all(12), children: [
              Padding(padding: const EdgeInsets.all(8), child: Text(t('افتح الحساب أو المنشور ونفّذ المهمة بنفسك ثم أكّد. التأكيد الكاذب يعرّض حسابك للحظر.', 'Open the account or post, do the task yourself, then confirm. False confirmations lead to a ban.'), style: const TextStyle(color: Colors.white60))),
              if (l.isEmpty) Padding(padding: const EdgeInsets.all(40), child: Center(child: Text(t('لا توجد مهام حاليًا، حاول لاحقًا', 'No tasks right now, try later')))),
              for (final x in l)
                Card(
                    color: cCard,
                    child: ListTile(
                        leading: Icon(x['kind'] == 'follow' ? Icons.person_add : Icons.favorite, color: cBlue),
                        title: Text('@${x['handle']}'),
                        subtitle: Text('${x['kind'] == 'follow' ? t('متابعة', 'Follow') : t('إعجاب', 'Like')} • +${x['reward']} 🪙'),
                        trailing: FilledButton(
                            onPressed: () async {
                              try {
                                await launchUrl(Uri.parse(x['url']), mode: LaunchMode.externalApplication);
                              } catch (_) {
                                if (c.mounted) toast(c, t('تعذّر فتح الرابط', 'Could not open link'));
                                return;
                              }
                              if (!c.mounted) return;
                              final ok = await showDialog<bool>(
                                  context: c,
                                  builder: (d) => AlertDialog(
                                      title: Text(t('هل نفّذت المهمة؟', 'Did you complete it?')),
                                      actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: Text(t('لا', 'No'))), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(t('نعم، نفّذتها', 'Yes')))]));
                              if (ok == true && c.mounted) {
                                final r = await rpc(c, 'claim_task', {'p_cid': x['id']});
                                if (r != null && c.mounted) {
                                  toast(c, '+${x['reward']} 🪙');
                                  rl();
                                }
                              }
                            },
                            child: Text(t('تنفيذ', 'Do')))))
            ]));
      });
}

class Campaigns extends StatefulWidget {
  const Campaigns({super.key});
  @override
  State<Campaigns> createState() => _CampS();
}

class _CampS extends State<Campaigns> {
  final h = TextEditingController(), url = TextEditingController();
  String kind = 'follow';
  int units = 100, ver = 0;

  Future<void> create() async {
    final handle = h.text.trim().replaceAll('@', '');
    if (!RegExp(r'^[A-Za-z0-9._]{1,30}$').hasMatch(handle)) return toast(context, t('اسم حساب إنستغرام غير صحيح', 'Invalid Instagram username'));
    final link = kind == 'follow' ? 'https://www.instagram.com/$handle/' : url.text.trim();
    final r = await rpc(context, 'create_campaign', {'p_handle': handle, 'p_kind': kind, 'p_url': link, 'p_units': units});
    if (r != null && mounted) {
      toast(context, t('تم إنشاء الحملة ✅', 'Campaign created ✅'));
      setState(() => ver++);
    }
  }

  @override
  Widget build(BuildContext c) => ListView(padding: const EdgeInsets.all(16), children: [
        Text(t('أنشئ حملة ترويجية', 'Create a campaign'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        SegmentedButton<String>(
            segments: [ButtonSegment(value: 'follow', label: Text(t('متابعة', 'Follow'))), ButtonSegment(value: 'like', label: Text(t('إعجاب', 'Like')))],
            selected: {kind},
            onSelectionChanged: (s) => setState(() => kind = s.first)),
        const SizedBox(height: 12),
        tf(h, t('اسم حساب إنستغرام', 'Instagram username')),
        if (kind == 'like') tf(url, t('رابط المنشور', 'Post link'), kt: TextInputType.url),
        DropdownButtonFormField<int>(
            value: units,
            decoration: InputDecoration(labelText: t('الباقة', 'Package')),
            items: [for (var i = 100; i <= 1000; i += 100) DropdownMenuItem(value: i, child: Text('$i ${t('وحدة', 'units')} — ${i * 8} 🪙'))],
            onChanged: (v) => setState(() => units = v ?? 100)),
        const SizedBox(height: 12),
        SizedBox(height: 48, child: FilledButton(onPressed: create, child: Text(t('إطلاق الحملة', 'Launch campaign')))),
        const Divider(height: 32),
        Text(t('حملاتي', 'My campaigns'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        Load(key: ValueKey(ver), () async => await sb.from('campaigns').select().order('created_at', ascending: false).limit(30), (c, d, rl) {
          final l = d as List;
          if (l.isEmpty) return Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(t('لا توجد حملات', 'No campaigns'))));
          return Column(children: [
            for (final x in l)
              Card(
                  color: cCard,
                  child: ListTile(
                      title: Text('@${x['handle']} • ${x['kind'] == 'follow' ? t('متابعة', 'Follow') : t('إعجاب', 'Like')}'),
                      subtitle: Padding(padding: const EdgeInsets.only(top: 6), child: LinearProgressIndicator(value: (x['done'] as int) / (x['units'] as int))),
                      trailing: Text('${x['done']}/${x['units']}'),
                      onTap: null,
                      leading: Switch(
                          value: x['active'] == true,
                          onChanged: (v) async {
                            await rpc(c, 'toggle_campaign', {'p_id': x['id'], 'p_active': v});
                            rl();
                          })))
          ]);
        })
      ]);
}

String why(String r) {
  const m = {
    'daily': ['مكافأة يومية', 'Daily reward'],
    'invite': ['دعوة صديق', 'Friend invite'],
    'task': ['مهمة', 'Task'],
    'daily_tasks': ['مكافأة 5 مهام', '5 tasks bonus'],
    'campaign': ['حملة ترويجية', 'Campaign'],
    'code': ['كود هدية', 'Promo code']
  };
  final v = m[r];
  return v == null ? r : t(v[0], v[1]);
}

class Wallet extends StatelessWidget {
  Wallet({super.key});
  @override
  Widget build(BuildContext c) => Load(() async => await sb.from('tx').select().order('created_at', ascending: false).limit(50), (c, d, rl) {
        final l = d as List;
        return RefreshIndicator(
            onRefresh: () async {
              await refresh();
              rl();
            },
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Center(child: ValueListenableBuilder(valueListenable: me, builder: (_, m, __) => Text('🪙 ${m?['coins'] ?? 0}', style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w900)))),
              const SizedBox(height: 12),
              if (l.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(t('لا توجد عمليات بعد', 'No transactions yet')))),
              for (final x in l)
                ListTile(
                    leading: Icon((x['amount'] as int) > 0 ? Icons.add_circle : Icons.remove_circle, color: (x['amount'] as int) > 0 ? Colors.greenAccent : Colors.redAccent),
                    title: Text(why('${x['reason']}')),
                    subtitle: Text('${x['created_at']}'.substring(0, 16).replaceFirst('T', ' ')),
                    trailing: Text('${(x['amount'] as int) > 0 ? '+' : ''}${x['amount']}', style: const TextStyle(fontWeight: FontWeight.bold)))
            ]));
      });
}

class Promo extends StatefulWidget {
  const Promo({super.key});
  @override
  State<Promo> createState() => _PromoS();
}

class _PromoS extends State<Promo> {
  final k = TextEditingController();
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: AppBar(title: Text(t('أكواد الهدايا', 'Promo Codes'))),
      body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            tf(k, t('أدخل الكود', 'Enter code')),
            SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                    onPressed: () async {
                      final r = await rpc(c, 'redeem_code', {'p_code': k.text});
                      if (r != null && c.mounted) {
                        toast(c, '+$r 🪙 🎉');
                        k.clear();
                      }
                    },
                    child: Text(t('استبدال', 'Redeem'))))
          ])));
}

class Profile extends StatelessWidget {
  Profile({super.key});
  @override
  Widget build(BuildContext c) => ValueListenableBuilder(
      valueListenable: me,
      builder: (_, m, __) => ListView(padding: const EdgeInsets.all(16), children: [
            const SizedBox(height: 12),
            const CircleAvatar(radius: 40, backgroundColor: cPurple, child: Icon(Icons.person, size: 44)),
            Center(child: Padding(padding: const EdgeInsets.all(8), child: Text('@${m?['username'] ?? ''}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)))),
            ListTile(leading: const Icon(Icons.confirmation_number), title: Text(t('أكواد الهدايا', 'Promo codes')), onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const Promo()))),
            ListTile(leading: const Icon(Icons.settings), title: Text(t('الإعدادات', 'Settings')), onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const Settings()))),
            if (m?['is_admin'] == true) ListTile(leading: const Icon(Icons.admin_panel_settings, color: cBlue), title: Text(t('لوحة تحكم المالك', 'Owner panel')), onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => const Admin()))),
            ListTile(
                leading: const Icon(Icons.logout, color: Colors.redAccent),
                title: Text(t('تسجيل الخروج', 'Logout')),
                onTap: () async {
                  await sb.auth.signOut();
                  me.value = null;
                  if (c.mounted) Navigator.pushAndRemoveUntil(c, MaterialPageRoute(builder: (_) => const Login()), (_) => false);
                })
          ]));
}

class Settings extends StatefulWidget {
  const Settings({super.key});
  @override
  State<Settings> createState() => _SetS();
}

class _SetS extends State<Settings> {
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: AppBar(title: Text(t('الإعدادات', 'Settings'))),
      body: ListView(children: [
        SwitchListTile(
            title: Text(t('اللغة العربية', 'Arabic language')),
            value: ar.value,
            onChanged: (v) {
              ar.value = v;
              setState(() {});
            }),
        ListTile(leading: const Icon(Icons.info_outline), title: const Text('FOLLOWX'), subtitle: const Text('v1.0.0 • Your Growth. Your Power.'))
      ]));
}

class Admin extends StatelessWidget {
  const Admin({super.key});
  @override
  Widget build(BuildContext c) => DefaultTabController(
      length: 4,
      child: Scaffold(
          appBar: AppBar(title: Text(t('لوحة المالك', 'Owner panel')), bottom: TabBar(isScrollable: true, tabs: [Tab(text: t('إحصائيات', 'Stats')), Tab(text: t('الأكواد', 'Codes')), Tab(text: t('المستخدمون', 'Users')), Tab(text: t('إعلان', 'Notify'))])),
          body: const TabBarView(children: [StatsTab(), CodesTab(), UsersTab(), NotifyTab()])));
}

class StatsTab extends StatelessWidget {
  const StatsTab({super.key});
  @override
  Widget build(BuildContext c) => Load(() async => await sb.rpc('admin_stats'), (c, d, rl) {
        final m = d as Map;
        const names = {'users': ['إجمالي المستخدمين', 'Total users'], 'active_today': ['نشطون اليوم', 'Active today'], 'coins_in_wallets': ['العملات في المحافظ', 'Coins in wallets'], 'active_campaigns': ['حملات نشطة', 'Active campaigns'], 'tasks_today': ['مهام اليوم', 'Tasks today']};
        return ListView(padding: const EdgeInsets.all(16), children: [for (final e in m.entries) Card(color: cCard, child: ListTile(title: Text(t(names[e.key]?[0] ?? '${e.key}', names[e.key]?[1] ?? '${e.key}')), trailing: Text('${e.value}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))))]);
      });
}

class CodesTab extends StatefulWidget {
  const CodesTab({super.key});
  @override
  State<CodesTab> createState() => _CodesS();
}

class _CodesS extends State<CodesTab> {
  final code = TextEditingController(), coins = TextEditingController(text: '2000'), uses = TextEditingController(text: '1'), days = TextEditingController(text: '0');
  int ver = 0;

  @override
  Widget build(BuildContext c) => ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: tf(code, t('الكود', 'Code'))),
          IconButton(onPressed: () => setState(() => code.text = 'FX${Random().nextInt(9000000) + 1000000}'), icon: const Icon(Icons.casino))
        ]),
        Wrap(spacing: 8, children: [for (final v in [2000, 5000, 10000]) ActionChip(label: Text('$v'), onPressed: () => setState(() => coins.text = '$v'))]),
        const SizedBox(height: 8),
        tf(coins, t('عدد العملات', 'Coins'), kt: TextInputType.number),
        tf(uses, t('عدد مرات الاستخدام', 'Max uses'), kt: TextInputType.number),
        tf(days, t('مدة الصلاحية بالأيام (0 = بلا انتهاء)', 'Valid days (0 = never)'), kt: TextInputType.number),
        SizedBox(
            height: 48,
            child: FilledButton(
                onPressed: () async {
                  final r = await rpc(c, 'admin_create_code', {'p_code': code.text, 'p_coins': int.tryParse(coins.text) ?? 0, 'p_max': int.tryParse(uses.text) ?? 1, 'p_days': int.tryParse(days.text) ?? 0});
                  if (r != null && c.mounted) {
                    toast(c, t('تم إنشاء الكود', 'Code created'));
                    setState(() => ver++);
                  }
                },
                child: Text(t('إنشاء كود', 'Create code')))),
        const Divider(height: 32),
        Load(key: ValueKey(ver), () async => await sb.rpc('admin_codes'), (c, d, rl) => Column(children: [
              for (final x in d as List)
                SwitchListTile(
                    title: Text('${x['code']} • ${x['coins']} 🪙'),
                    subtitle: Text('${x['used']}/${x['max_uses']} ${t('استخدام', 'uses')}${x['expires_at'] == null ? '' : ' • ${x['expires_at']}'.substring(0, 25)}'),
                    value: x['active'] == true,
                    onChanged: (v) async {
                      await rpc(c, 'admin_toggle_code', {'p_code': x['code'], 'p_active': v});
                      rl();
                    })
            ]))
      ]);
}

class UsersTab extends StatefulWidget {
  const UsersTab({super.key});
  @override
  State<UsersTab> createState() => _UsersS();
}

class _UsersS extends State<UsersTab> {
  final q = TextEditingController();
  String s = '';
  @override
  Widget build(BuildContext c) => ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: q, decoration: InputDecoration(labelText: t('بحث باسم المستخدم', 'Search username'), suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: () => setState(() => s = q.text.trim())))),
        Load(key: ValueKey(s), () async => await sb.rpc('admin_users', params: {'p_q': s}), (c, d, rl) => Column(children: [
              for (final x in d as List)
                SwitchListTile(
                    secondary: Icon((x['claims_1h'] as int) > 20 ? Icons.warning_amber : Icons.person, color: (x['claims_1h'] as int) > 20 ? Colors.orangeAccent : null),
                    title: Text('@${x['username']} • ${x['coins']} 🪙'),
                    subtitle: Text('${t('مهام آخر ساعة', 'Tasks last hour')}: ${x['claims_1h']}'),
                    value: x['banned'] == true,
                    onChanged: (v) async {
                      await rpc(c, 'admin_ban', {'p_id': x['id'], 'p_ban': v});
                      rl();
                    })
            ]))
      ]);
}

class NotifyTab extends StatefulWidget {
  const NotifyTab({super.key});
  @override
  State<NotifyTab> createState() => _NotS();
}

class _NotS extends State<NotifyTab> {
  final b = TextEditingController();
  @override
  Widget build(BuildContext c) => Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        tf(b, t('نص الإعلان للمستخدمين', 'Announcement text')),
        SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
                onPressed: () async {
                  if (b.text.trim().isEmpty) return;
                  final r = await rpc(c, 'admin_post', {'p_body': b.text});
                  if (r != null && c.mounted) {
                    toast(c, t('تم النشر', 'Posted'));
                    b.clear();
                  }
                },
                child: Text(t('نشر', 'Publish'))))
      ]));
}
