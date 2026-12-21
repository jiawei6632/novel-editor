import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'library.dart';
import 'config.dart';
part 'workspace.dart';
part 'reader.dart';

const green = Color(0xff216a5e),
    mint = Color(0xffe4f1eb),
    ink = Color(0xff243432),
    gray = Color(0xff677a75),
    line = Color(0xffe2e7e2),
    paper = Color(0xfff8f9f6);
const gap = SizedBox(height: 14), space = SizedBox(width: 10);
const small = TextStyle(fontSize: 12, color: gray);
const strong = TextStyle(fontWeight: FontWeight.w600, color: ink, fontSize: 16);
final messenger = GlobalKey<ScaffoldMessengerState>();
void say(String text) {
  messenger.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: endpoint,
    publishableKey: publishable,
    authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
  );
  runApp(const Editor());
}

class Editor extends StatelessWidget {
  const Editor({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '小说编辑器',
    debugShowCheckedModeBanner: false,
    scaffoldMessengerKey: messenger,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      fontFamily: 'Noto',
      useMaterial3: true,
      scaffoldBackgroundColor: paper,
      colorScheme: ColorScheme.fromSeed(
        seedColor: green,
        primary: green,
        surface: Colors.white,
        onSurface: ink,
      ),
      dividerColor: line,
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
        isDense: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: line),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
    ),
    builder: (context, child) {
      final size = MediaQuery.sizeOf(context);
      if (!kIsWeb || size.width >= 760 || size.height < 480) return child!;
      return ColoredBox(
        color: paper,
        child: Column(
          children: [
            Expanded(child: child!),
            Container(
              height: 60,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 18),
              child: const Text(
                '小说编辑器  ·  Web',
                style: TextStyle(
                  fontFamily: 'Noto',
                  decoration: TextDecoration.none,
                  fontSize: 12,
                  color: gray,
                ),
              ),
            ),
          ],
        ),
      );
    },
    home: const Gate(),
  );
}

class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  final client = Supabase.instance.client;
  late StreamSubscription<AuthState> listener;
  Library? library;
  String? user;
  Object? error;
  @override
  void initState() {
    super.initState();
    user = client.auth.currentUser?.id;
    load();
    listener = client.auth.onAuthStateChange.listen(
      (s) {
        final next = s.session?.user.id;
        if (user != next) {
          user = next;
          load();
        }
      },
      onError: (Object e) {
        say('暂时离线，本机改动会保留');
      },
    );
  }

  Future<void> load() async {
    final expected = user;
    setState(() {
      library?.dispose();
      library = null;
      error = null;
    });
    try {
      final lib = await Library.open(client: client, project: project);
      if (mounted && user == expected) {
        setState(() => library = lib);
      } else {
        lib.dispose();
      }
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  @override
  void dispose() {
    listener.cancel();
    library?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => library == null
      ? Scaffold(
          body: Center(
            child: error == null
                ? const CircularProgressIndicator()
                : FilledButton(
                    onPressed: load,
                    child: const Text('无法打开本机书库，请允许浏览器存储后重试'),
                  ),
          ),
        )
      : Workspace(key: ValueKey(user), lib: library!, client: client);
}

Widget brand() => const Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Icon(Icons.auto_stories_rounded, size: 29, color: green),
    SizedBox(width: 9),
    Text(
      '小说编辑器',
      style: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: green,
        letterSpacing: 1,
      ),
    ),
  ],
);
Widget btn(
  String label,
  IconData icon,
  VoidCallback action, {
  bool primary = false,
}) => primary
    ? FilledButton.icon(
        onPressed: action,
        icon: Icon(icon, size: 18),
        label: Text(label),
      )
    : TextButton.icon(
        onPressed: action,
        icon: Icon(icon, size: 18),
        label: Text(label),
      );
Widget box(Widget child, {Color color = Colors.white, double pad = 16}) =>
    Container(
      width: double.infinity,
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: line),
      ),
      child: child,
    );
Widget input(
  String label,
  TextEditingController c, {
  int lines = 1,
  bool password = false,
  bool read = false,
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: TextField(
    controller: c,
    readOnly: read,
    obscureText: password,
    minLines: lines,
    maxLines: lines == 1 ? 1 : 12,
    decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
  ),
);
String shortDate(dynamic time) =>
    DateTime.parse(time).toLocal().toString().substring(5, 16);
String number(String text) =>
    text.replaceAll(RegExp(r'\s'), '').runes.length.toString();
