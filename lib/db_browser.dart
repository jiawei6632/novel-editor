import 'package:sembast_web/sembast_web.dart';

Future<Database> openLibrary(String name) =>
    databaseFactoryWeb.openDatabase(name);
